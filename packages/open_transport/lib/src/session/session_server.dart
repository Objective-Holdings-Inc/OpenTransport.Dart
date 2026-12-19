import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../serialization/wire_reason.dart';
import 'authenticated.dart';
import 'call_shape.dart';
import 'client_push_result.dart';
import 'credential_expiry.dart';
import 'credential_validation.dart';
import 'duplex.dart';
import 'frame_bytes.dart';
import 'frame_codec.dart';
import 'frame_reason.dart';
import 'frame_type.dart';
import 'hello.dart';
import 'message_walk.dart';
import 'operation_descriptor.dart';
import 'operation_handler.dart';
import 'problem.dart';
import 'problem_codes.dart';
import 'protocol_codec.dart';
import 'protocol_text.dart';
import 'refreshed.dart';
import 'session_cancelled.dart';
import 'session_clock.dart';
import 'session_close_code.dart';
import 'session_frame.dart';
import 'session_limits.dart';
import 'session_options.dart';
import 'session_principal.dart';
import 'session_transport_kind.dart';
import 'stream_reset_code.dart';

/// The server side of spec/session.md over an abstract duplex session: handshake, refresh in the
/// order of OT-SES-252, expiry plus grace, drain, and `OPEN` of operations.
final class SessionServer {
  /// Builds a server for one duplex session.
  factory SessionServer({
    required DuplexSession transport,
    required SessionOptions options,
    required CredentialValidator validator,
    required OperationCatalog catalog,
    OperationHandler? handler,
  }) {
    options.validate();
    return SessionServer._(transport, options, validator, catalog, handler);
  }

  SessionServer._(
    this._transport,
    this._options,
    this._validator,
    this._catalog,
    this._handler,
  );

  final DuplexSession _transport;
  final SessionOptions _options;
  final CredentialValidator _validator;
  final OperationCatalog _catalog;
  final OperationHandler? _handler;
  final _controlWrite = _ServerMutex();
  final List<DateTime> _refreshReceipts = [];
  final List<_LiveStream> _live = [];

  /// The bytes the session holds to send, charged against the per-session budget (OT-SES-930).
  late final _SessionBuffer _buffer = _SessionBuffer(
    _options.sessionBufferBytes,
  );

  /// The client channels that are open (OT-SES-612), by key: one per hub and session. A channel takes calls from the hub
  /// once its `END` was read (OT-SES-613).
  final Map<String, _ChannelBox> _channels = {};

  /// The waits of `whenClientChannelReady`, by hub path.
  final Map<String, Completer<bool>> _channelWaits = {};
  bool _channelWaitsEnded = false;
  final Completer<void> _abort = Completer<void>();
  final Set<void Function()> _onAbort = <void Function()>{};
  bool _aborted = false;
  StreamSubscription<Uint8List>? _datagrams;
  Completer<void>? _idle;
  SessionPrincipal? _principal;
  DateTime? _expiry;
  DateTime? _lastAcceptedRefresh;
  bool _ready = false;
  bool _draining = false;
  bool _anonymous = false;
  bool _closing = false;
  bool _handshakeTimedOut = false;
  late DateTime _handshakeDeadlineAt;
  int _openOperations = 0;
  SessionTimer? _handshakeTimer;
  SessionTimer? _expiryTimer;
  Future<void>? _run;
  Future<Uint8List?>? _pendingControlRead;
  bool _stopping = false;

  /// The principal after a successful `AUTHENTICATE` or `REFRESH`; null before readiness and in an
  /// anonymous session (OT-SES-226).
  SessionPrincipal? get principal => _principal;

  /// The capped credential expiry, or null before readiness.
  DateTime? get expiry => _expiry;

  /// Whether the server has sent `AUTHENTICATED`.
  bool get isReady => _ready;

  /// The close code when the session has closed.
  SessionCloseCode? get closeCode => _transport.closeCode;

  /// How many accepted operation streams are still running.
  ///
  /// The cap of OT-SES-951 is concurrent; finished calls are not retained (OT-SES-257).
  int get liveStreamCount => _live.length;

  /// Runs the handshake, then the control loop, until the session closes.
  Future<void> run() async {
    _datagrams = _transport.datagrams.listen((_) {
      unawaited(_close(SessionCloseCode.protocolViolation));
    });
    final accept = _acceptLoop();
    try {
      await _handshake();
      if (_transport.closeCode != null || _stopping) {
        return;
      }
      await _controlLoop();
    } on SessionCancelled {
      if (_transport.closeCode == null && !_closing && !_stopping) {
        await _close(SessionCloseCode.done);
      }
    } finally {
      _stopping = true;
      _endChannelWaits();
      // The session is over, however it ended: mark stopping and abort before awaiting datagram cancel so no
      // pending terminal write or stream problem can race a peer close into resetting internal-error (OT-SES-241).
      _completeAbort();
      _handshakeTimer?.cancel();
      _expiryTimer?.cancel();
      _transport.cancelPending();
      await _datagrams?.cancel();
      try {
        await accept;
      } on SessionCancelled {
        // The accept loop ends with the session.
      }
    }
  }

  /// Starts [run] on the event loop.
  void start() {
    _run = run();
  }

  /// Writes `DRAIN`, refuses new operation streams, then closes `going-away` (OT-SES-230).
  Future<void> drain() async {
    if (_closing) {
      return;
    }
    Completer<void>? idle;
    if (!_draining) {
      _draining = true;
      _endChannelWaits();
      if (_openOperations != 0) {
        idle = Completer<void>();
        _idle = idle;
      }
    }
    try {
      await _writeControl(FrameBytes.encode(SessionFrame.drain));
    } on SessionCancelled {
      // The session ended while `DRAIN` waited to be written: there is nothing left to drain.
      return;
    }
    if (idle != null) {
      final deadline = Completer<void>();
      final timer = _options.clock.schedule(_options.drainDeadline, () {
        if (!deadline.isCompleted) {
          deadline.complete();
        }
      });
      await Future.any([idle.future, deadline.future]);
      timer.cancel();
    }
    await _close(SessionCloseCode.goingAway);
  }

  /// Closes at once as `auth-expired` (OT-SES-225 revocation).
  Future<void> revoke() => _close(SessionCloseCode.authExpired);

  /// Queues one server-to-client call, a `PUSH` of the `push` operation [operationKey], on the open client channel of its
  /// hub (OT-SES-611, OT-SES-613). It does not wait for the peer to read. [write] writes the value of the call in the
  /// session codec.
  ///
  /// A call is queued from this moment until the transport has taken its last byte, and goes out in the order it was
  /// sent. A channel takes calls from the moment its `END` was read; at 1,024 queued calls or 4 MiB of payload the
  /// channel ends with `PROBLEM` 503 `client-too-slow` after the calls already queued, and this and every later call is
  /// [ClientPushResult.closed] until the client opens the channel again (OT-SES-612).
  Future<ClientPushResult> push(
    String operationKey,
    ClientPushWrite write,
  ) async {
    final hub = _hubOfPush(operationKey);
    if (hub == null) {
      return ClientPushResult.closed;
    }
    // A call to a channel that does not take calls is closed before anything of it is built (OT-SES-950).
    final open = _channels['$hub/client'];
    if (open == null || !open.takesCalls || _closing || _stopping) {
      return ClientPushResult.closed;
    }
    Uint8List? value;
    if (write(_transport.codec, (bytes) => value = bytes) != WireReason.none ||
        value == null) {
      return ClientPushResult.refused;
    }
    Uint8List? payload;
    final reason = ProtocolCodec.writePush(
      _transport.codec,
      operationKey,
      value!,
      (bytes) => payload = bytes,
    );
    if (reason != WireReason.none ||
        payload == null ||
        payload!.length > SessionLimits.messagePayload) {
      return ClientPushResult.refused;
    }
    // The writer of the value is the application's code: it can have called `endClientChannel` or `push` meanwhile.
    final box = _channels['$hub/client'];
    if (box == null || !box.takesCalls || _closing || _stopping) {
      return ClientPushResult.closed;
    }
    final calls = box.calls + 1;
    final bytes = box.payloadBytes + payload!.length;
    if (calls > SessionLimits.clientChannelQueueCalls ||
        bytes > SessionLimits.clientChannelQueueBytes) {
      // The queue is full: the channel ends after the calls already queued, and this call is not one of them.
      box.terminal = true;
      _armChannelDeadline(box);
      box.pulse();
      return ClientPushResult.closed;
    }
    // The call is kept as the frame that goes on the wire, so what the application hands over is not held or changed. It is
    // built before it is charged: a frame that cannot be built leaves nothing held.
    final frame = FrameBytes.encodePayload(FrameType.push, _transport.codec, (
      take,
    ) {
      take(payload!);
      return WireReason.none;
    });
    // A queued call is charged its payload plus 64 bytes to the budget of the session, and the session closes `overloaded`
    // when it would pass it (OT-SES-930, OT-SES-613).
    final charge = payload!.length + SessionLimits.frameHoldOverhead;
    if (!_buffer.tryHold(charge)) {
      unawaited(_close(SessionCloseCode.overloaded));
      return ClientPushResult.closed;
    }
    box
      ..pending.add(_ChannelNote(frame, payload!.length, charge))
      ..calls = calls
      ..payloadBytes = bytes;
    if (calls == SessionLimits.clientChannelQueueCalls ||
        bytes == SessionLimits.clientChannelQueueBytes) {
      box.terminal = true;
      _armChannelDeadline(box);
    }
    box.pulse();
    return ClientPushResult.queued;
  }

  /// Completes when the client channel of the hub at [hubKey] (its path, the key of its channel without `/client`) takes
  /// calls: its `END` was read (OT-SES-610, OT-SES-613). Completes at once when it does already. Completes `false` when the
  /// session closes, drains or is disposed first, or when the hub ends first (`endClientChannel`); a channel that ended is
  /// waited for again on the next one the client opens (OT-SES-612). `true` is a snapshot: the channel can end before the
  /// caller resumes, so a later `push` can still be [ClientPushResult.closed].
  ///
  /// Throws [ArgumentError] when the catalog has no client channel of that hub.
  Future<bool> whenClientChannelReady(String hubKey) {
    final key = '$hubKey/client';
    final descriptor = _catalog.tryGet(key);
    if (descriptor?.shape != CallShape.clientChannel ||
        descriptor?.hubKey != hubKey) {
      throw ArgumentError.value(
        hubKey,
        'hubKey',
        'The catalog has no client channel of this hub.',
      );
    }
    if (_channelWaitsEnded || _closing || _stopping || _draining) {
      return Future<bool>.value(false);
    }
    final box = _channels[key];
    if (box != null && box.takesCalls) {
      return Future<bool>.value(true);
    }
    return (_channelWaits[key] ??= Completer<bool>()).future;
  }

  /// The hub at [hubKey] has ended: its open client channel sends the calls already queued, then `END` (OT-SES-613). A
  /// channel that is already ending for `client-too-slow` keeps that ending.
  void endClientChannel(String hubKey) {
    final key = '$hubKey/client';
    _completeChannelWait(key, ready: false);
    final box = _channels[key];
    if (box == null || box.stopped || box.terminal) {
      return;
    }
    box.hubEnded = true;
    _armChannelDeadline(box);
    box.pulse();
  }

  /// The hub of a `push` operation, from the catalog. Null when [operationKey] is no `push` operation of a hub.
  String? _hubOfPush(String operationKey) {
    final descriptor = _catalog.tryGet(operationKey);
    return descriptor?.shape == CallShape.push ? descriptor?.hubKey : null;
  }

  /// The channel at [key] stops being the open one of its hub: a client that has read its terminal frame opens it again
  /// (OT-SES-612), so this runs before that frame is written. A later channel of the hub is never touched.
  void _freeChannel(String key, _ChannelBox box) {
    if (identical(_channels[key], box)) {
      _channels.remove(key);
    }
  }

  void _completeChannelWait(String channelKey, {required bool ready}) {
    final wait = _channelWaits.remove(channelKey);
    if (wait != null && !wait.isCompleted) {
      wait.complete(ready);
    }
  }

  /// Starts the deadline of OT-SES-944 for what is left of a channel that must end: the moment its queue reached a limit
  /// or the hub ended it. The calls queued, the `PROBLEM` or the `END` must be taken by the transport by then.
  void _armChannelDeadline(_ChannelBox box) {
    // A channel whose END was not read has no frame to write yet: the deadline runs from the moment the writer reaches it.
    if (box.deadlineTimer != null || box.stopped || !box.ready) {
      return;
    }
    box.deadlineStart = _options.clock.utcNow;
    box.deadlineTimer = _options.clock.schedule(
      _options.terminalWriteDeadline,
      () {
        if (!_isSessionEnding && !box.deadlineExpired.isCompleted) {
          box.deadlineExpired.complete();
        }
        unawaited(_expireChannel(box));
      },
    );
  }

  /// The channel did not end in time (OT-SES-944): the stream is reset `internal-error` and its slot is released. A
  /// `PROBLEM` in flight is bounded by its own write (`endWithProblem`).
  Future<void> _expireChannel(_ChannelBox box) async {
    final call = box.call;
    if (box.stopped ||
        box.problemInFlight ||
        call == null ||
        call.isCancelled ||
        call.isEnded ||
        _isSessionEnding) {
      return;
    }
    final release = box.releaseOperation;
    _freeChannel(box.key!, box);
    box.release();
    release?.call();
    // Route through `OperationCall.endWithProblem` with `Duration.zero` so `_abandoned` (`isEnded`) and
    // `cancel()` are set synchronously before awaiting `_inner.reset(internalError)`: a `_rejudgeLive`
    // pass visiting a snapshot entry taken before expiry exits immediately without writing `PROBLEM 403`
    // after reset or double-resetting `internal-error` (OT-SES-501).
    await call.endWithProblem(
      ProblemCodes.internalError,
      clock: _options.clock,
      deadline: Duration.zero,
      sessionIsEnding: () => _isSessionEnding,
      handlerDone: Future<void>.value(),
    );
  }

  /// Ends every wait of `whenClientChannelReady` with `false`, and refuses later ones: the session closes, drains or stops.
  void _endChannelWaits() {
    _channelWaitsEnded = true;
    for (final wait in _channelWaits.values) {
      if (!wait.isCompleted) {
        wait.complete(false);
      }
    }
    _channelWaits.clear();
  }

  /// Writes the calls of a channel as they are queued (OT-SES-613), then the `PROBLEM` 503 `client-too-slow` of a full
  /// queue or the `END` of a hub that ended. Returns when the channel ends: the client stopped it, the call was
  /// cancelled, or the session ends. The queue is released when it returns.
  Future<void> _writeChannel(_ChannelBox box, OperationCall call) async {
    // What ends the channel wakes the loop once; the loop waits only on the box.
    unawaited(call.cancellation.then((_) => box.pulse()));
    try {
      while (!box.stopped &&
          call.stream.peerReset == null &&
          !call.isCancelled &&
          !_isSessionEnding) {
        if (box.pending.isNotEmpty) {
          final note = box.pending.removeFirst();
          try {
            await call.stream.write(note.frame, abandon: call.cancellation);
          } finally {
            // The frame is written, or the write ended: it is no longer held.
            _buffer.release(note.charge);
          }
          if (!box.stopped) {
            box
              ..calls -= 1
              ..payloadBytes -= note.payloadBytes;
          }
          continue;
        }
        if (box.terminal) {
          // The deadline of OT-SES-944 runs from the moment the queue reached its limit, which the calls ahead of this
          // frame may have used up.
          box.problemInFlight = true;
          _freeChannel(box.key!, box);
          await call.endWithProblem(
            ProblemCodes.clientTooSlow,
            clock: _options.clock,
            deadline: box.deadlineExpired.isCompleted
                ? Duration.zero
                : box.deadlineLeft(
                    _options.clock.utcNow,
                    _options.terminalWriteDeadline,
                  ),
            sessionIsEnding: () => _isSessionEnding,
            handlerDone: Future<void>.value(),
            onSessionEnd: _addAbortListener,
            expired: box.deadlineExpired.future,
          );
          return;
        }
        if (box.hubEnded) {
          _freeChannel(box.key!, box);
          await call.writeEnd();
          box.deadlineTimer?.cancel();
          return;
        }
        await box.wait();
      }
    } on SessionCancelled {
      // The call was cancelled or the session is closing.
    } on StateError {
      // The transport closed the stream.
    } finally {
      // The channel is over, however it ended: a handler that waits for the cancellation returns, and the slot is freed.
      call.cancel();
      box.release();
    }
  }

  /// Stops the server: a session still open closes `going-away` (OT-SES-231), so no handler runs on
  /// past the expiry that this server no longer watches. Pending control reads and writes end first, so
  /// the run does not wait for the transport. This future completes when the run has ended and the
  /// close that this call started has completed, which is as long as that close takes; a close that
  /// was already running (a revoke, the expiry) is not awaited. A close that throws still ends the
  /// run, and its error reaches the caller.
  Future<void> dispose() async {
    _stopping = true;
    _endChannelWaits();
    _handshakeTimer?.cancel();
    _expiryTimer?.cancel();
    _completeAbort();
    _transport.cancelPending();
    Object? closeError;
    StackTrace? closeStack;
    if (_transport.closeCode == null && !_closing) {
      try {
        await _close(SessionCloseCode.goingAway);
      } on Object catch (error, stackTrace) {
        closeError = error;
        closeStack = stackTrace;
      }
    }
    final run = _run;
    if (run != null) {
      try {
        await run;
      } on SessionCancelled {
        // The run ends with dispose.
      }
    }
    if (closeError != null) {
      Error.throwWithStackTrace(closeError, closeStack!);
    }
  }

  /// OT-SES-353: charges the payload of a `MESSAGE` of a client that is about to be handed to a handler, from its bytes, by the
  /// walk of OT-SES-354, before any value is decoded or judged. Returns false when the charge does not fit the budget of the
  /// session: the session closes `overloaded`, with no `PROBLEM`, and the message is not handed over. A message that fits is
  /// handed to the handler at once, so its charge is returned in the same step.
  bool _chargeMessage(Uint8List payload) {
    final charge = MessageWalk.charge(
      _transport.codec,
      payload,
      _buffer.available,
    );
    if (!_buffer.tryHold(charge)) {
      unawaited(_close(SessionCloseCode.overloaded));
      return false;
    }
    _buffer.release(charge);
    return true;
  }

  Future<void> _handshake() async {
    // OT-SES-227: the deadline of the validation is the end of the handshake budget.
    _handshakeDeadlineAt = _options.clock.utcNow.add(_options.handshakeTimeout);
    _handshakeTimer = _options.clock.schedule(_options.handshakeTimeout, () {
      if (_ready || _closing || _stopping) {
        return;
      }
      _handshakeTimedOut = true;
      _completeAbort();
    });
    try {
      final first = await _readControl();
      if (first == null) {
        await _closeControlEnd();
        return;
      }
      if (first.type != FrameType.hello) {
        await _close(SessionCloseCode.protocolViolation);
        return;
      }
      final hello = ProtocolCodec.readHello(_transport.codec, first.payload);
      if (hello.reason != WireReason.none ||
          hello.value == null ||
          !hello.value!.isVersionWellFormed) {
        await _close(SessionCloseCode.protocolViolation);
        return;
      }
      final serverHello = FrameBytes.encodePayload(
        FrameType.hello,
        _transport.codec,
        (take) => ProtocolCodec.writeHello(
          _transport.codec,
          Hello(_catalog.version),
          take,
        ),
      );
      await _writeControl(serverHello);
      if (hello.value!.major != CatalogVersion.major(_catalog.version)) {
        await _close(SessionCloseCode.versionMismatch);
        return;
      }
      final second = await _readControl();
      if (second == null) {
        await _closeControlEnd();
        return;
      }
      if (second.type != FrameType.authenticate) {
        await _close(SessionCloseCode.protocolViolation);
        return;
      }
      final authenticate = ProtocolCodec.readAuthenticate(
        _transport.codec,
        second.payload,
      );
      if (authenticate.reason != WireReason.none ||
          authenticate.value == null) {
        await _close(SessionCloseCode.protocolViolation);
        return;
      }
      final token = authenticate.value!.token;
      if (token != null && !ProtocolText.isTokenWellFormed(token)) {
        await _close(SessionCloseCode.protocolViolation);
        return;
      }
      if (token == null && !_options.allowAnonymous) {
        await _refuseAuthenticate();
        return;
      }
      final now = _options.clock.utcNow;
      // OT-SES-226: a null token is never validated, so nothing a validator returns can become the
      // principal of a session without a token. The anonymous session has no principal and lasts the
      // credential cap.
      final CredentialValidation? validation = token == null
          ? null
          : await _validate(
              token,
              now,
              deadlineAt: _handshakeDeadlineAt,
              handshake: true,
            );
      if (token != null && (validation == null || _closing || _stopping)) {
        return;
      }
      if (validation != null &&
          (!validation.accepted || validation.principal == null)) {
        await _refuseAuthenticate();
        return;
      }
      final acceptedExpiry = CredentialExpiry.cap(
        now,
        validation?.expiry,
        _options.maximumCredentialLifetime,
      );
      if (!CredentialExpiry.isLaterThan(acceptedExpiry, now)) {
        await _refuseAuthenticate();
        return;
      }
      final hold = _options.holdAuthentication;
      if (hold != null) {
        final peekAbort = Completer<void>();
        final peek = _readControlForPeek(peekAbort);
        final peeked = await Future.any<Object?>([
          hold.then<Object?>((_) => const _HoldDone()),
          peek.then<Object?>((frame) => frame ?? const _EmptyControl()),
          _abort.future.then<Object?>((_) => const _AbortMark()),
        ]);
        if (peeked is _AbortMark) {
          throw const SessionCancelled();
        }
        if (peeked is! _HoldDone) {
          if (!_stopping && !_closing) {
            await _close(SessionCloseCode.protocolViolation);
          }
          return;
        }
        if (!peekAbort.isCompleted) {
          peekAbort.complete();
        }
        SessionFrame? taken;
        try {
          taken = await peek;
        } on SessionCancelled {
          // The peek is abandoned so the control loop owns the next read.
        }
        if (taken != null) {
          // The frame came in the same turn as the hold ended: it is judged like one that came during it.
          if (!_stopping && !_closing) {
            await _close(SessionCloseCode.protocolViolation);
          }
          return;
        }
        await hold;
      }
      if (_stopping || _closing) {
        return;
      }
      if (_handshakeTimedOut) {
        // The budget passed in the turn the hold ended: the abort was taken for the abandoned peek above.
        await _close(SessionCloseCode.handshakeTimeout);
        return;
      }
      final sendAt = _options.clock.utcNow;
      // OT-SES-226: the anonymous lifetime is the cap from the send, so `expiresIn` equals it exactly.
      final expiry = token == null
          ? CredentialExpiry.cap(
              sendAt,
              null,
              _options.maximumCredentialLifetime,
            )
          : acceptedExpiry;
      if (!CredentialExpiry.isLaterThan(expiry, sendAt)) {
        await _refuseAuthenticate();
        return;
      }
      final microseconds = CredentialExpiry.expiresInMicroseconds(
        expiry,
        sendAt,
        _options.maximumCredentialLifetime,
      );
      if (microseconds <= 0) {
        await _refuseAuthenticate();
        return;
      }
      _principal = validation?.principal;
      _expiry = expiry;
      _anonymous = token == null;
      _handshakeTimer?.cancel();
      _handshakeTimer = null;
      _scheduleExpiry(expiry);
      final authenticated = FrameBytes.encodePayload(
        FrameType.authenticated,
        _transport.codec,
        (take) => ProtocolCodec.writeAuthenticated(
          _transport.codec,
          Authenticated(microseconds),
          take,
        ),
      );
      // OT-SES-223: the server is ready from the moment it hands `AUTHENTICATED` to the transport, and not when the transport
      // reports the write complete, which it may do long after the peer has read the frame: a stream that arrives while the
      // write is pending is served.
      _ready = !_closing && !_stopping;
      await _writeControl(authenticated);
    } on SessionCancelled {
      if (_closing || _stopping) {
        return;
      }
      if (_handshakeTimedOut) {
        await _close(SessionCloseCode.handshakeTimeout);
      }
    } finally {
      _handshakeTimer?.cancel();
      _handshakeTimer = null;
    }
  }

  Future<void> _controlLoop() async {
    while (!_stopping && _transport.closeCode == null) {
      final SessionFrame? frame;
      try {
        frame = await _readControl();
      } on SessionCancelled {
        return;
      }
      if (frame == null) {
        await _closeControlEnd();
        return;
      }
      switch (frame.type) {
        case FrameType.refresh:
          await _handleRefresh(frame);
        default:
          await _close(SessionCloseCode.protocolViolation);
          return;
      }
    }
  }

  Future<void> _handleRefresh(SessionFrame frame) async {
    if (!_ready || _anonymous) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    final now = _options.clock.utcNow;
    _refreshReceipts.add(now);
    const window = Duration(seconds: SessionLimits.refreshFloodWindowSeconds);
    _refreshReceipts.removeWhere((at) => now.difference(at) > window);
    if (_refreshReceipts.length > SessionLimits.refreshFloodCount) {
      await _close(SessionCloseCode.overloaded);
      return;
    }
    final refresh = ProtocolCodec.readRefresh(_transport.codec, frame.payload);
    if (refresh.reason != WireReason.none ||
        refresh.value == null ||
        !ProtocolText.isTokenWellFormed(refresh.value!.token)) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    final lastAccepted = _lastAcceptedRefresh;
    if (lastAccepted != null &&
        now.difference(lastAccepted) <
            const Duration(seconds: SessionLimits.refreshMinIntervalSeconds)) {
      await _writeProblem(ProblemCodes.tooManyCalls);
      return;
    }
    // OT-SES-261: one deadline from the start of step 2 covers the validation and the policy.
    final deadlineAt = now.add(_options.refreshValidationDeadline);
    final validation = await _validate(
      refresh.value!.token,
      now,
      deadlineAt: deadlineAt,
      handshake: false,
    );
    if (validation == null) {
      return;
    }
    final nextExpiry = CredentialExpiry.cap(
      now,
      validation.expiry,
      _options.maximumCredentialLifetime,
    );
    final incoming = validation.principal;
    if (!validation.accepted ||
        incoming == null ||
        !CredentialExpiry.isLaterThan(nextExpiry, now)) {
      await _writeProblem(ProblemCodes.unauthenticated);
      return;
    }
    final current = _principal;
    if (current == null || !incoming.sameSubject(current)) {
      await _writeProblem(ProblemCodes.subjectChanged);
      await _close(SessionCloseCode.subjectChanged);
      return;
    }
    final sessionExpiry = _expiry;
    if (sessionExpiry != null && !nextExpiry.isAfter(sessionExpiry)) {
      await _writeProblem(ProblemCodes.staleCredential);
      return;
    }
    final policyOk = await _bounded(
      () => _options.refreshPolicy.accept(current, incoming),
      deadlineAt: deadlineAt,
      handshake: false,
    );
    if (policyOk == null) {
      return;
    }
    if (!policyOk) {
      await _writeProblem(ProblemCodes.forbidden);
      return;
    }
    final sendAt = _options.clock.utcNow;
    if (!CredentialExpiry.isLaterThan(nextExpiry, sendAt)) {
      await _writeProblem(ProblemCodes.unauthenticated);
      return;
    }
    final microseconds = CredentialExpiry.expiresInMicroseconds(
      nextExpiry,
      sendAt,
      _options.maximumCredentialLifetime,
    );
    if (microseconds <= 0) {
      await _writeProblem(ProblemCodes.unauthenticated);
      return;
    }
    _principal = incoming;
    _expiry = nextExpiry;
    // OT-SES-252: the gap is from the last accepted REFRESH. The check above
    // already ran, before validation, against the previous accept.
    _lastAcceptedRefresh = _options.clock.utcNow;
    final live = List<_LiveStream>.of(_live);
    _scheduleExpiry(nextExpiry);
    final refreshed = FrameBytes.encodePayload(
      FrameType.refreshed,
      _transport.codec,
      (take) => ProtocolCodec.writeRefreshed(
        _transport.codec,
        Refreshed(microseconds),
        take,
      ),
    );
    await _writeControl(refreshed);
    // The hook is informative (appendix A). OT-SES-253 still re-judges when it
    // throws. The server then cannot go on, so the session closes
    // internal-error (section 4.7, OT-SES-240) after that re-judge: closing
    // first would skip the stream PROBLEM (OT-SES-241), and a control PROBLEM
    // after REFRESHED would be a second answer (OT-SES-251).
    var hookFailed = false;
    final refreshedHook = _options.onCredentialRefreshed;
    if (refreshedHook != null) {
      try {
        refreshedHook(incoming);
      } on Object {
        hookFailed = true;
      }
    }
    await _rejudgeLive(live, incoming);
    if (hookFailed && !_closing && !_stopping) {
      await _close(SessionCloseCode.internalError);
    }
  }

  Future<void> _rejudgeLive(
    List<_LiveStream> live,
    SessionPrincipal next,
  ) async {
    for (final stream in live) {
      if (!stream.descriptor.isLongLived) {
        continue;
      }
      final required = stream.descriptor.roles;
      if (required == null || next.holdsAny(required)) {
        continue;
      }
      try {
        await stream.call.endWithProblem(
          ProblemCodes.forbidden,
          clock: _options.clock,
          deadline: _options.rejudgeDeadline,
          sessionIsEnding: () => _isSessionEnding,
          handlerDone: stream.handlerDone.future,
          onSessionEnd: _addAbortListener,
        );
      } on SessionCancelled {
        // The handler already finished the stream.
      } on StateError {
        // The transport closed the stream.
      }
    }
  }

  Future<void> _acceptLoop() async {
    await for (final stream in _transport.acceptStreams()) {
      if (!_tryAdmit()) {
        try {
          await stream.reset(StreamResetCode.refused);
        } on StateError {
          // The session is closing.
        }
        continue;
      }
      unawaited(_runOperation(stream));
    }
  }

  /// Whether the session is ending: a close or a stop has begun, or the wall clock is at or past
  /// expiry plus grace. The last starts the close, for an expiry timer that fires late (a suspended
  /// host, a blocked event loop) or has not yet run (OT-SES-225).
  bool _isEnding() {
    if (_closing || _stopping) {
      return true;
    }
    if (!_isExpired()) {
      return false;
    }
    unawaited(_close(SessionCloseCode.authExpired));
    return true;
  }

  bool _isExpired() {
    final current = _expiry;
    return current != null &&
        !_options.clock.utcNow.isBefore(current.add(_options.expiryGrace));
  }

  /// Drain, readiness, the concurrent cap and the end of the session are one decision (OT-SES-230,
  /// OT-SES-951, OT-SES-225).
  bool _tryAdmit() {
    if (!_ready ||
        _draining ||
        _openOperations >= SessionLimits.operationStreams ||
        _isEnding()) {
      return false;
    }
    _openOperations++;
    return true;
  }

  Future<void> _runOperation(DuplexStream stream) async {
    _LiveStream? live;
    String? channel;
    _ChannelBox? box;
    var operationReleased = false;
    void releaseOperation() {
      if (operationReleased) {
        return;
      }
      operationReleased = true;
      if (live != null) {
        _live.remove(live);
      }
      if (_openOperations > 0) {
        _openOperations--;
      }
      if (_openOperations == 0) {
        final idle = _idle;
        if (idle != null && !idle.isCompleted) {
          idle.complete();
        }
      }
    }

    try {
      // Section 12: `OPEN` within 10 s of the stream opening, else reset `timeout`, which releases
      // the slot of the concurrent cap.
      final late = Completer<void>();
      final timer = _options.clock.schedule(
        const Duration(seconds: SessionLimits.openDeadlineSeconds),
        () {
          if (!late.isCompleted) {
            late.complete();
          }
        },
      );
      final Object? first;
      try {
        first = await Future.any<Object?>([
          stream.read(),
          late.future.then<Object?>((_) => const _TimeoutMark()),
        ]);
      } finally {
        timer.cancel();
      }
      if (first is _TimeoutMark) {
        await stream.reset(StreamResetCode.timeout);
        return;
      }
      // The stream was admitted while the session was serving; its `OPEN` can come after the end began.
      if (_isEnding()) {
        await stream.reset(StreamResetCode.refused);
        return;
      }
      final raw = first as Uint8List?;
      if (raw == null || raw.isEmpty) {
        await stream.reset(StreamResetCode.frameError);
        return;
      }
      final decoded = FrameCodec.tryRead(
        raw,
        _transport.transport,
        SessionLimits.messagePayload,
      );
      if (decoded.reason == FrameReason.frameTooLarge) {
        await stream.reset(StreamResetCode.tooLarge);
        return;
      }
      if (decoded.reason != FrameReason.none ||
          decoded.frame == null ||
          decoded.consumed != raw.length) {
        if (decoded.reason == FrameReason.frameOrder ||
            decoded.frame?.type == FrameType.hello) {
          await _close(SessionCloseCode.protocolViolation);
          return;
        }
        await stream.reset(StreamResetCode.frameError);
        return;
      }
      final frame = decoded.frame!;
      if (frame.type == FrameType.hello) {
        await _close(SessionCloseCode.protocolViolation);
        return;
      }
      if (frame.type != FrameType.open) {
        await stream.reset(StreamResetCode.frameError);
        return;
      }
      // OT-SES-353: the payload of an `OPEN` is charged from its bytes, by the walk of OT-SES-354, before the value is decoded and
      // judged; a charge that does not fit closes the session `overloaded` with no `PROBLEM`. It is released once the value is
      // judged (refused, or handed over to the call), before any `PROBLEM` is queued.
      final charge = MessageWalk.charge(
        _transport.codec,
        frame.payload,
        _buffer.available,
      );
      if (!_buffer.tryHold(charge)) {
        await _close(SessionCloseCode.overloaded);
        return;
      }
      final OpenRead open;
      try {
        open = ProtocolCodec.readOpen(
          _transport.codec,
          frame.payload,
          _catalog,
        );
      } finally {
        _buffer.release(charge);
      }
      if (open.isPush) {
        await _writeStreamProblem(stream, ProblemCodes.notAllowed);
        return;
      }
      if (open.isUnknown) {
        await _writeStreamProblem(stream, ProblemCodes.unknownOperation);
        return;
      }
      if (open.reason != WireReason.none || open.value == null) {
        await _writeStreamProblem(
          stream,
          ProblemCodes.create(400, 'invalid-data', detail: open.reason.code),
        );
        return;
      }
      final descriptor = _catalog.tryGet(open.value!.operation);
      if (descriptor == null) {
        await _writeStreamProblem(stream, ProblemCodes.unknownOperation);
        return;
      }
      var principal = _principal;
      final requiredRoles = descriptor.roles;
      if (requiredRoles != null) {
        // OT-SES-316 before OT-SES-312: a non-null roles list (empty deny-all included) needs an
        // authenticated principal first (401), then at least one matching role (403).
        if (principal == null || _anonymous) {
          await _writeStreamProblem(stream, ProblemCodes.unauthenticated);
          return;
        }
        if (!principal.holdsAny(requiredRoles)) {
          await _writeStreamProblem(stream, ProblemCodes.forbidden);
          return;
        }
      }
      if (descriptor.shape == CallShape.clientChannel) {
        // OT-SES-313: no channel of this hub is open on this session. The key of a channel names its hub.
        if (_channels.containsKey(descriptor.key)) {
          await _writeStreamProblem(stream, ProblemCodes.clientAlreadyOpen);
          return;
        }
        box = _channels[descriptor.key] = _ChannelBox(_buffer)
          ..key = descriptor.key;
        channel = descriptor.key;
        // OT-SES-320: the client direction of a channel is `OPEN`, `END`; the handler runs once the `END` is read.
        final fault = await _channelFault(stream);
        if (fault != null) {
          // A stream the client reset, or a session that is ending, needs no reset of ours.
          if (stream.peerReset == null && !_isEnding()) {
            await stream.reset(fault);
          }
          return;
        }
        // The wait for the `END` is a window in which a refresh, a close or the expiry can come: the call is judged again
        // against the session as it is now (OT-SES-253, OT-SES-225).
        if (_isEnding()) {
          await stream.reset(StreamResetCode.refused);
          return;
        }
        principal = _principal;
        final channelRoles = descriptor.roles;
        if (channelRoles != null && (principal == null || _anonymous)) {
          await _writeStreamProblem(
            stream,
            ProblemCodes.unauthenticated,
            clientEnded: true,
          );
          return;
        }
        if (channelRoles != null &&
            (principal == null || !principal.holdsAny(channelRoles))) {
          await _writeStreamProblem(
            stream,
            ProblemCodes.forbidden,
            clientEnded: true,
          );
          return;
        }
      }
      final charged = _ChargedStream(
        stream,
        _transport.transport,
        _chargeMessage,
      );
      late final OperationCall call;
      call = OperationCall(
        operation: descriptor,
        open: open.value!,
        principal: principal,
        // The handler reads the stream through the charge of OT-SES-353: a `MESSAGE` is charged before it is handed over.
        stream: charged,
        codec: _transport.codec,
        transport: _transport.transport,
        clock: _options.clock,
        terminalWriteDeadline: _options.terminalWriteDeadline,
        onSessionEnd: _addAbortListener,
        sessionIsEnding: () => _isSessionEnding,
        onTerminalDeadlineReset: () {
          if (channel != null && box != null) {
            _freeChannel(channel, box);
          }
          box?.release();
          releaseOperation();
          call.cancel();
        },
      );
      charged.onRefused = call.cancel;
      live = _LiveStream(descriptor, call);
      _live.add(live);
      // OT-SES-501: a reset by the client stops the call, at any time; a channel stops taking calls.
      unawaited(
        stream.whenPeerReset.then((_) {
          box?.release();
          call.cancel();
        }),
      );
      Future<void>? writer;
      if (box != null) {
        unawaited(_watchChannel(stream, call, box));
        // The channel takes calls from the moment its END was read (OT-SES-613).
        box
          ..call = call
          ..releaseOperation = releaseOperation
          ..ready = true;
        if (box.hubEnded) {
          _armChannelDeadline(box);
        }
        _completeChannelWait(channel!, ready: !box.hubEnded);
        writer = _writeChannel(box, call);
      }
      final handler = _handler;
      if (handler == null) {
        if (writer != null) {
          // The hub is the application's, through `push` and `endClientChannel`: the channel lives until one of them,
          // the client, or the session ends it.
          await writer;
        } else {
          await call.writeEnd();
        }
        return;
      }
      var handlerReturned = false;
      try {
        await handler.handle(call);
        handlerReturned = true;
      } on SessionCancelled {
        rethrow;
      } on Object catch (error, stackTrace) {
        // OT-SES-410: a failed handler ends the call with 500 `internal-error` and the code name only;
        // what it threw goes to the host's log, never to the wire. The call ends first, so a log hook
        // that throws cannot leave the direction open. The `PROBLEM` is bounded by OT-SES-944: a write of the queue of a
        // channel that waits for the peer is abandoned, and the stream is reset `internal-error` at the deadline.
        try {
          // A call that the server itself cancelled (a re-judge, the end of a channel) is ended by the rule that cancelled it.
          if (stream.peerReset == null &&
              !call.isCancelled &&
              !_isSessionEnding) {
            if (box != null) {
              _freeChannel(box.key!, box);
              box.release();
            }
            await call.endWithProblem(
              ProblemCodes.internalError,
              clock: _options.clock,
              deadline: _options.terminalWriteDeadline,
              sessionIsEnding: () => _isSessionEnding,
              handlerDone: Future<void>.value(),
              onSessionEnd: _addAbortListener,
            );
          }
        } finally {
          _options.onHostFault?.call(error, stackTrace);
        }
      } finally {
        if (writer != null) {
          if (handlerReturned && box != null && !box.stopped) {
            // The handler is done and the channel is still open: the hub has ended it, as `endClientChannel` does. What is
            // queued is sent, then `END` (OT-SES-613), inside the deadline of OT-SES-944.
            box.hubEnded = true;
            _armChannelDeadline(box);
            box.pulse();
          } else {
            // The call is over: the queue of the channel stops. A write of the queue that waits for the peer is abandoned,
            // so this does not wait for the peer.
            call.cancel();
            box?.release();
          }
          await writer;
        }
      }
    } on SessionCancelled {
      // The session is closing or the call was demoted.
    } on StateError {
      // The transport closed the stream.
    } finally {
      if (channel != null) {
        if (box != null) {
          _freeChannel(channel, box);
        }
        box?.release();
        // The call is over and nothing will read the client direction again: a read the watcher still has pending ends.
        stream.cancelRead();
      }
      if (live != null) {
        if (!live.handlerDone.isCompleted) {
          live.handlerDone.complete();
        }
        live.call.requestTeardown(live.call.seal);
        _live.remove(live);
      }
      releaseOperation();
    }
  }

  /// The reset that the next frame of a client channel earns: null when it is `END` and nothing more of it (OT-SES-320),
  /// `too-large` for a frame over the limit (OT-SES-340), else `frame-error`.
  Future<StreamResetCode?> _channelFault(DuplexStream stream) async {
    final raw = await stream.read();
    if (raw == null || raw.isEmpty) {
      // The stream ended without its `END`. A binding that refused it has reset it already; the reset here frees the stream
      // of a binding that needs it (native) and is a no-op for the others.
      return StreamResetCode.frameError;
    }
    final decoded = FrameCodec.tryRead(
      raw,
      _transport.transport,
      SessionLimits.messagePayload,
    );
    if (decoded.reason == FrameReason.frameTooLarge) {
      return StreamResetCode.tooLarge;
    }
    if (decoded.reason == FrameReason.none &&
        decoded.consumed == raw.length &&
        decoded.frame?.type == FrameType.end) {
      return null;
    }
    return StreamResetCode.frameError;
  }

  /// Reads the client direction of an open channel to its end; a frame after `END` is refused (OT-SES-330, OT-SES-105). A
  /// read that fails because the stream closed ends the call as well. A reset by the client cancels every call
  /// (`whenPeerReset`), so a channel's handler returns and the channel can be opened again.
  Future<void> _watchChannel(
    DuplexStream stream,
    OperationCall call,
    _ChannelBox box,
  ) async {
    try {
      final more = await stream.read();
      if (more == null) {
        if (stream.refusal != null) {
          // The binding refused the stream (a frame after `END`, one too large): the call and the channel end.
          box.release();
          call.cancel();
        }
        return;
      }
      box.release();
      call.cancel();
      await stream.reset(
        FrameCodec.tryRead(
                  more,
                  _transport.transport,
                  SessionLimits.messagePayload,
                ).reason ==
                FrameReason.frameTooLarge
            ? StreamResetCode.tooLarge
            : StreamResetCode.frameError,
      );
    } on StateError {
      box.release();
      call.cancel();
    } on SessionCancelled {
      // The session is closing.
    }
  }

  Future<void> _writeStreamProblem(
    DuplexStream stream,
    Problem problem, {
    bool clientEnded = false,
  }) async {
    if (_isSessionEnding) {
      return;
    }
    final bytes = FrameBytes.encodePayload(
      FrameType.problem,
      _transport.codec,
      (take) => ProtocolCodec.writeProblem(_transport.codec, problem, take),
    );
    final stop = Completer<void>();
    var expired = false;
    var finished = false;
    var wrote = false;
    SessionTimer? timer;
    void cancelWait({required bool timedOut}) {
      if (finished || stop.isCompleted) {
        return;
      }
      expired = timedOut;
      timer?.cancel();
      stop.complete();
    }

    final detachAbort = _addAbortListener(() => cancelWait(timedOut: false));
    try {
      if (stop.isCompleted || _isSessionEnding) {
        return;
      }
      timer = _options.clock.schedule(_options.terminalWriteDeadline, () {
        cancelWait(timedOut: !_isSessionEnding);
      });
      await stream.write(bytes, terminal: true, abandon: stop.future);
      await stream.finish();
      wrote = true;
      timer.cancel();
      if (!clientEnded && !_isSessionEnding) {
        await stream.reset(StreamResetCode.cancel);
      }
    } on SessionCancelled {
      if (!wrote && expired && !_isSessionEnding) {
        try {
          await stream.reset(StreamResetCode.internalError);
        } on StateError {
          // The transport closed the stream first.
        } on SessionCancelled {
          // The session is closing.
        }
      }
      rethrow;
    } finally {
      finished = true;
      detachAbort();
      timer?.cancel();
    }
  }

  /// Validates a token inside its deadline: see [_bounded].
  Future<CredentialValidation?> _validate(
    String token,
    DateTime now, {
    required DateTime deadlineAt,
    required bool handshake,
  }) => _bounded(
    () => _validator.validate(token, now),
    deadlineAt: deadlineAt,
    handshake: handshake,
  );

  /// Runs one host hook of a credential check (the validator, or the refresh policy) inside its
  /// deadline: the end of the handshake budget for `AUTHENTICATE` (OT-SES-227, the handshake timer
  /// of OT-SES-222, not a second timer), and for `REFRESH` the one deadline of OT-SES-261 counted
  /// from the start of the validation, which the validator and the policy share. Returns null when
  /// the session closed here or is already closing: the deadline passed or the hook failed, so the
  /// session closes `internal-error` with no `PROBLEM`, and a result that completes later is dropped
  /// (the hook's future is still listened to, so a late error is not left unhandled but reported). A
  /// fault, a late one included, is reported to [SessionOptions.onHostFault]; nothing of it reaches
  /// the wire.
  ///
  /// A hook that blocks its caller cannot be interrupted on one isolate, and its result then
  /// arrives before any timer can run. The result is judged against [deadlineAt] on the clock, so
  /// a result that arrives at or after the deadline is discarded all the same.
  Future<T?> _bounded<T extends Object>(
    FutureOr<T> Function() hook, {
    required DateTime deadlineAt,
    required bool handshake,
  }) async {
    final timeout = Completer<void>();
    final remaining = deadlineAt.difference(_options.clock.utcNow);
    final timer = handshake
        ? null
        : _options.clock.schedule(
            remaining > Duration.zero ? remaining : Duration.zero,
            () {
              if (!timeout.isCompleted) {
                timeout.complete();
              }
            },
          );
    try {
      // Any failure of the hook, a `SessionCancelled` of its own included, is a fault of the
      // check, not a stop of this session. `Future.sync` turns a synchronous throw into the same.
      final judging = Future<T>.sync(hook)
          .then<Object?>((value) => value, onError: _HostFault.new);
      final futures = <Future<Object?>>[
        judging,
        _abort.future.then<Object?>((_) => const _AbortMark()),
      ];
      if (!handshake) {
        futures.add(timeout.future.then<Object?>((_) => const _TimeoutMark()));
      }
      final winner = await Future.any(futures);
      if (winner is _AbortMark || winner is _TimeoutMark) {
        // The hook is still running: a failure of it that comes later is reported all the same.
        unawaited(
          judging.then<void>((late) {
            if (late is _HostFault) {
              _options.onHostFault?.call(late.error, late.stackTrace);
            }
          }),
        );
      }
      try {
        if (_closing || _stopping) {
          return null;
        }
        final expired =
            winner is _TimeoutMark ||
            _isPast(deadlineAt) ||
            (handshake && _handshakeTimedOut);
        if (expired || winner is _HostFault) {
          await _close(SessionCloseCode.internalError);
          return null;
        }
        if (winner is _AbortMark) {
          throw const SessionCancelled();
        }
        return winner as T;
      } finally {
        // After the session is closed, so a log hook that throws cannot keep it open.
        if (winner is _HostFault) {
          _options.onHostFault?.call(winner.error, winner.stackTrace);
        }
      }
    } finally {
      timer?.cancel();
    }
  }

  bool _isPast(DateTime deadlineAt) =>
      !_options.clock.utcNow.isBefore(deadlineAt);

  Future<void> _refuseAuthenticate() async {
    await _writeProblem(ProblemCodes.unauthenticated);
    await _close(SessionCloseCode.unauthenticated);
  }

  Future<void> _writeProblem(Problem problem) async {
    final bytes = FrameBytes.encodePayload(
      FrameType.problem,
      _transport.codec,
      (take) => ProtocolCodec.writeProblem(_transport.codec, problem, take),
    );
    await _writeControl(bytes);
  }

  Future<void> _writeControl(Uint8List frame) {
    if (_closing) {
      return Future<void>.value();
    }
    return _controlWrite.run(
      () => _transport.control.write(frame, abandon: _abort.future),
    );
  }

  /// The control read in flight. A read that a race abandoned (the peek of a held authentication) is
  /// the next reader's read, so at most one control read is pending and no frame goes to a reader
  /// nobody awaits (issue 15). The read leaves the slot only when a reader takes its result
  /// ([_readControlUntil]): a frame that arrives while no reader waits is still there for the next one.
  Future<Uint8List?> _controlBytes() =>
      _pendingControlRead ??= _transport.control.read();

  Future<SessionFrame?> _readControl() => _readControlUntil(null);

  Future<SessionFrame?> _readControlForPeek(Completer<void> peekAbort) =>
      _readControlUntil(peekAbort.future);

  /// Takes the next control frame, unless [stop] or the end of the session comes first.
  Future<SessionFrame?> _readControlUntil(Future<void>? stop) async {
    final read = _controlBytes();
    var abandoned = false;
    try {
      final winner = await Future.any<Object?>([
        ?stop?.then<Object?>((_) => const _AbortMark()),
        _abort.future.then<Object?>((_) => const _AbortMark()),
        read.then<Object?>((value) => value ?? const _EmptyControl()),
      ]);
      if (winner is _AbortMark) {
        abandoned = true;
        throw const SessionCancelled();
      }
      if (winner is _EmptyControl) {
        return null;
      }
      return await _decodeControl(winner as Uint8List);
    } finally {
      if (!abandoned && identical(_pendingControlRead, read)) {
        _pendingControlRead = null;
      }
    }
  }

  Future<SessionFrame?> _decodeControl(Uint8List raw) async {
    if (raw.isEmpty) {
      return null;
    }
    final decoded = FrameCodec.tryRead(
      raw,
      _transport.transport,
      SessionLimits.messagePayload,
    );
    if (decoded.reason != FrameReason.none ||
        decoded.frame == null ||
        decoded.consumed != raw.length) {
      await _close(SessionCloseCode.protocolViolation);
      return null;
    }
    return decoded.frame;
  }

  /// Arms the one-shot expiry timer for the time left until [expiry] plus grace, in place of any
  /// earlier one (OT-SES-225).
  ///
  /// The wait is rounded up to a whole millisecond, the unit of a system timer, which drops the
  /// rest: a wait of 0.4 ms would be a timer of 0 ms that runs at once and, finding the clock still
  /// early, arms again until the clock passes the deadline. A timer can run before the deadline
  /// (it counts on another clock than the wall clock read here); the session then waits for the
  /// remainder, so it ends at the deadline and not at the next event that happens to close it.
  void _scheduleExpiry(DateTime expiry) {
    _expiryTimer?.cancel();
    final left = expiry
        .add(_options.expiryGrace)
        .difference(_options.clock.utcNow);
    final due = left <= Duration.zero
        ? Duration.zero
        : Duration(milliseconds: (left.inMicroseconds + 999) ~/ 1000);
    _expiryTimer = _options.clock.schedule(due, () {
      final current = _expiry;
      if (current == null || _closing || _stopping) {
        return;
      }
      if (!_isExpired()) {
        _scheduleExpiry(current);
        return;
      }
      unawaited(_close(SessionCloseCode.authExpired));
    });
  }

  Future<void> _closeControlEnd() async {
    if (_transport.closeCode != null || _closing || _stopping) {
      return;
    }
    await _close(SessionCloseCode.protocolViolation);
  }

  Future<void> _close(SessionCloseCode code) async {
    if (_closing && _transport.closeCode != null) {
      return;
    }
    _closing = true;
    _endChannelWaits();
    _handshakeTimer?.cancel();
    _expiryTimer?.cancel();
    _completeAbort();
    await _transport.close(code);
    _stopping = true;
  }

  static void _noop() {}

  bool get _isSessionEnding =>
      _closing || _stopping || _transport.closeCode != null;

  void Function() _addAbortListener(void Function() listener) {
    if (_aborted || _isSessionEnding) {
      listener();
      return _noop;
    }
    _onAbort.add(listener);
    return () => _onAbort.remove(listener);
  }

  void _completeAbort() {
    _aborted = true;
    for (final box in List<_ChannelBox>.of(_channels.values)) {
      box.deadlineTimer?.cancel();
      box.call?.cancel();
      box.pulse();
    }
    final listeners = List<void Function()>.of(_onAbort);
    _onAbort.clear();
    for (final listener in listeners) {
      listener();
    }
    if (!_abort.isCompleted) {
      _abort.complete();
    }
  }
}

/// An open client channel: the queue of the calls the hub sent and what ended it (OT-SES-613).
final class _ChannelBox {
  _ChannelBox(this._buffer);

  final _SessionBuffer _buffer;

  /// The key of the channel (the hub's `client` operation).
  String? key;

  /// Whether the hub's calls are taken: the `END` was read and nothing has ended the channel or is ending it.
  bool get takesCalls => ready && !stopped && !hubEnded && !terminal;

  /// The call that serves the channel, once the client's `END` was read.
  OperationCall? call;
  void Function()? releaseOperation;

  /// The client's `END` was read: the channel takes calls.
  bool ready = false;

  /// The client reset the channel, sent a frame after `END`, the call ended, or the deadline passed.
  bool stopped = false;

  /// The hub ended: the channel sends what is queued, then `END`.
  bool hubEnded = false;

  /// The queue reached a limit: the channel sends what is queued, then `PROBLEM` 503 `client-too-slow`.
  bool terminal = false;

  /// The `PROBLEM` is being written, inside its own deadline.
  bool problemInFlight = false;

  /// The deadline of OT-SES-944 for the end of the channel, and the moment it started.
  final Completer<void> deadlineExpired = Completer<void>();
  SessionTimer? deadlineTimer;
  DateTime? deadlineStart;

  /// The calls queued and not yet taken by the transport.
  final Queue<_ChannelNote> pending = Queue<_ChannelNote>();
  int calls = 0;
  int payloadBytes = 0;
  Completer<void> _signal = Completer<void>();

  /// A future that completes at the next [pulse].
  Future<void> wait() => _signal.future;

  /// Wakes the writer of the channel.
  void pulse() {
    final signal = _signal;
    _signal = Completer<void>();
    signal.complete();
  }

  /// What is left of the deadline at [now], clamped to `[Duration.zero, deadline]`.
  Duration deadlineLeft(DateTime now, Duration deadline) {
    final start = deadlineStart;
    if (start == null || !now.isAfter(start)) {
      return deadline;
    }
    final elapsed = now.difference(start);
    if (elapsed < Duration.zero || elapsed >= deadline) {
      return Duration.zero;
    }
    return deadline - elapsed;
  }

  /// The channel stopped taking calls: nothing more is written, and the queue and the deadline are dropped.
  void release() {
    stopped = true;
    call = null;
    releaseOperation = null;
    deadlineTimer?.cancel();
    for (final note in pending) {
      _buffer.release(note.charge);
    }
    pending.clear();
    calls = 0;
    payloadBytes = 0;
    pulse();
  }
}

/// One queued call: the `PUSH` frame as it goes on the wire, the size of its payload, and what it holds of the session budget.
final class _ChannelNote {
  _ChannelNote(this.frame, this.payloadBytes, this.charge);

  final Uint8List frame;
  final int payloadBytes;

  /// What the note holds of the per-session budget: its payload plus 64 bytes.
  final int charge;
}

/// The per-session byte budget of OT-SES-930: what the session holds to send, against [limit].
final class _SessionBuffer {
  _SessionBuffer(this.limit);

  final int limit;
  int _held = 0;

  /// The bytes that can still be charged.
  int get available => limit - _held;

  /// Charges [bytes] when they fit under [limit]; false, and nothing charged, when they do not.
  bool tryHold(int bytes) {
    if (_held + bytes > limit) {
      return false;
    }
    _held += bytes;
    return true;
  }

  /// Returns [bytes] to the budget. More than what is held, or less than nothing, is a defect of the caller.
  void release(int bytes) {
    if (bytes < 0 || bytes > _held) {
      // No `StateError`: the writers treat a `StateError` as a stream that closed and would hide the defect.
      throw _BudgetError(
        'released $bytes bytes of the session budget, $_held are held',
      );
    }
    _held -= bytes;
  }
}

/// The stream of a call as its handler reads it: a `MESSAGE` of the client is charged to the budget of the session before it is
/// handed over (OT-SES-353). A message whose charge does not fit is not handed over: the read returns null, and the stream
/// reports the refusal `overloaded` (a binding's own refusal of a frame, never a clean end of the client's direction), so a handler
/// does not answer a `missing-end`; the session closes with no `PROBLEM`, and the call is cancelled, so that nothing more is written.
final class _ChargedStream implements DuplexStream {
  _ChargedStream(this._inner, this._transport, this._charge);

  final DuplexStream _inner;
  final SessionTransportKind _transport;
  final bool Function(Uint8List payload) _charge;
  StreamResetCode? _refused;

  /// Runs when a charge does not fit: the call is cancelled. Set once the call exists.
  void Function()? onRefused;

  @override
  Future<Uint8List?> read() async {
    if (_refused != null) {
      // The refusal sticks: nothing more is handed to a call whose session is closing, whatever would still fit.
      return null;
    }
    final raw = await _inner.read();
    if (_refused != null) {
      return null;
    }
    if (raw == null || raw.isEmpty || raw[0] != FrameType.message.wire) {
      return raw;
    }
    final decoded = FrameCodec.tryRead(
      raw,
      _transport,
      SessionLimits.messagePayload,
    );
    final frame = decoded.frame;
    if (decoded.reason != FrameReason.none ||
        frame == null ||
        decoded.consumed != raw.length) {
      // A frame the codec refuses is the transport's to refuse: it is no message to charge.
      return raw;
    }
    if (_charge(frame.payload)) {
      return raw;
    }
    _refused = StreamResetCode.overloaded;
    onRefused?.call();
    return null;
  }

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) => _inner.write(frame, terminal: terminal, abandon: abandon);

  @override
  void cancelRead() => _inner.cancelRead();

  @override
  Future<void> finish() => _inner.finish();

  @override
  Future<void> reset(StreamResetCode code) => _inner.reset(code);

  @override
  StreamResetCode? get peerReset => _inner.peerReset;

  @override
  StreamResetCode? get refusal => _refused ?? _inner.refusal;

  @override
  Future<StreamResetCode> get whenPeerReset => _inner.whenPeerReset;
}

final class _LiveStream {
  _LiveStream(this.descriptor, this.call);

  final OperationDescriptor descriptor;
  final OperationCall call;

  /// Completes when the handler returns, before the call is sealed.
  final Completer<void> handlerDone = Completer<void>();
}

final class _HoldDone {
  const _HoldDone();
}

final class _EmptyControl {
  const _EmptyControl();
}

final class _AbortMark {
  const _AbortMark();
}

final class _TimeoutMark {
  const _TimeoutMark();
}

/// A host hook threw or failed.
final class _HostFault {
  const _HostFault(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

final class _ServerMutex {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() body) {
    final previous = _tail;
    final current = Completer<void>();
    _tail = current.future;
    return previous.then((_) => body()).whenComplete(current.complete);
  }
}

/// The accounting of the session budget broke (a release of more than is held): a defect of this library.
final class _BudgetError extends Error {
  _BudgetError(this.message);

  final String message;

  @override
  String toString() => 'The session buffer budget: $message';
}
