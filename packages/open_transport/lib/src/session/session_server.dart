import 'dart:async';
import 'dart:typed_data';

import '../serialization/wire_reason.dart';
import 'authenticated.dart';
import 'call_shape.dart';
import 'credential_expiry.dart';
import 'credential_validation.dart';
import 'duplex.dart';
import 'frame_bytes.dart';
import 'frame_codec.dart';
import 'frame_reason.dart';
import 'frame_type.dart';
import 'hello.dart';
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

  /// The keys of the client channels that are open (OT-SES-612): one per hub and session.
  final Set<String> _openChannels = {};
  final Completer<void> _abort = Completer<void>();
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
      await _datagrams?.cancel();
      _stopping = true;
      _handshakeTimer?.cancel();
      _expiryTimer?.cancel();
      _transport.cancelPending();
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

  /// Stops the server: a session still open closes `going-away` (OT-SES-231), so no handler runs on
  /// past the expiry that this server no longer watches. Pending control reads and writes end first, so
  /// the run does not wait for the transport. This future completes when the run has ended and the
  /// close that this call started has completed, which is as long as that close takes; a close that
  /// was already running (a revoke, the expiry) is not awaited. A close that throws still ends the
  /// run, and its error reaches the caller.
  Future<void> dispose() async {
    _stopping = true;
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
      await _writeControl(authenticated);
      // OT-SES-223: streams are served only once `AUTHENTICATED` has been sent, not while its write
      // waits for the peer.
      _ready = !_closing && !_stopping;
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
      if (next.holdsAny(stream.descriptor.roles)) {
        continue;
      }
      try {
        await stream.call.endWithProblem(
          ProblemCodes.forbidden,
          clock: _options.clock,
          deadline: _options.rejudgeDeadline,
          sessionEnded: _abort.future,
          sessionIsEnding: () => _stopping || _closing,
          handlerDone: stream.handlerDone.future,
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
      final open = ProtocolCodec.readOpen(
        _transport.codec,
        frame.payload,
        _catalog,
      );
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
      if (principal == null || _anonymous) {
        await _writeStreamProblem(stream, ProblemCodes.unauthenticated);
        return;
      }
      if (!principal.holdsAny(descriptor.roles)) {
        await _writeStreamProblem(stream, ProblemCodes.forbidden);
        return;
      }
      if (descriptor.shape == CallShape.clientChannel) {
        // OT-SES-313: no channel of this hub is open on this session. The key of a channel names its hub.
        if (!_openChannels.add(descriptor.key)) {
          await _writeStreamProblem(stream, ProblemCodes.clientAlreadyOpen);
          return;
        }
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
        if (principal == null || !principal.holdsAny(descriptor.roles)) {
          await _writeStreamProblem(
            stream,
            ProblemCodes.forbidden,
            clientEnded: true,
          );
          return;
        }
      }
      final call = OperationCall(
        operation: descriptor,
        open: open.value!,
        principal: principal,
        stream: stream,
        codec: _transport.codec,
        transport: _transport.transport,
      );
      live = _LiveStream(descriptor, call);
      _live.add(live);
      if (channel != null) {
        unawaited(_watchChannel(stream, call));
      }
      final handler = _handler;
      if (handler == null) {
        await call.writeEnd();
        return;
      }
      try {
        await handler.handle(call);
      } on SessionCancelled {
        rethrow;
      } on Object catch (error, stackTrace) {
        // OT-SES-410: a failed handler ends the call with 500 `internal-error` and the code name only;
        // what it threw goes to the host's log, never to the wire. The call ends first, so a log hook
        // that throws cannot leave the direction open.
        try {
          if (stream.peerReset == null && !_closing && !_stopping) {
            await call.writeProblem(ProblemCodes.internalError);
          }
        } finally {
          _options.onHostFault?.call(error, stackTrace);
        }
      }
    } on SessionCancelled {
      // The session is closing or the call was demoted.
    } on StateError {
      // The transport closed the stream.
    } finally {
      if (channel != null) {
        _openChannels.remove(channel);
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
  }

  /// The reset that the next frame of a client channel earns: null when it is `END` and nothing more of it (OT-SES-320),
  /// `too-large` for a frame over the limit (OT-SES-340), else `frame-error`.
  Future<StreamResetCode?> _channelFault(DuplexStream stream) async {
    final raw = await stream.read();
    if (raw == null || raw.isEmpty) {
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

  /// Reads the client direction of an open channel to its end. A reset by the client while it reads cancels the call, so
  /// that its handler returns and the channel can be opened again (OT-SES-612); a frame after `END` is refused
  /// (OT-SES-330, OT-SES-105). A read that fails because the stream closed ends the call as well.
  Future<void> _watchChannel(DuplexStream stream, OperationCall call) async {
    try {
      final more = await stream.read();
      if (more == null) {
        if (stream.peerReset != null) {
          call.cancel();
        }
        return;
      }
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
      call.cancel();
    } on SessionCancelled {
      // The session is closing.
    }
  }

  /// Writes [problem] and ends the server direction. A `PROBLEM` sent before the client's `END` is followed by a reset with
  /// `cancel`: a `STOP_SENDING` on WebTransport, a `RESET` on the WebSocket (OT-SES-332, OT-SES-500). [clientEnded] says
  /// the `END` was read.
  Future<void> _writeStreamProblem(
    DuplexStream stream,
    Problem problem, {
    bool clientEnded = false,
  }) async {
    final bytes = FrameBytes.encodePayload(
      FrameType.problem,
      _transport.codec,
      (take) => ProtocolCodec.writeProblem(_transport.codec, problem, take),
    );
    await stream.write(bytes);
    await stream.finish();
    if (!clientEnded) {
      await stream.reset(StreamResetCode.cancel);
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
    _handshakeTimer?.cancel();
    _expiryTimer?.cancel();
    _completeAbort();
    await _transport.close(code);
    _stopping = true;
  }

  void _completeAbort() {
    if (!_abort.isCompleted) {
      _abort.complete();
    }
  }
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
