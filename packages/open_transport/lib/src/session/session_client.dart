import 'dart:async';
import 'dart:typed_data';

import '../serialization/wire_reason.dart';
import 'authenticate.dart';
import 'duplex.dart';
import 'frame_bytes.dart';
import 'frame_codec.dart';
import 'frame_reason.dart';
import 'frame_type.dart';
import 'hello.dart';
import 'lost_connection.dart';
import 'open.dart';
import 'problem.dart';
import 'problem_codes.dart';
import 'protocol_codec.dart';
import 'protocol_text.dart';
import 'refresh.dart';
import 'refresh_schedule.dart';
import 'session_cancelled.dart';
import 'session_client_channel.dart';
import 'session_clock.dart';
import 'session_close_code.dart';
import 'session_codec_kind.dart';
import 'session_frame.dart';
import 'session_limits.dart';
import 'session_options.dart';
import 'session_transport_kind.dart';

/// The client's token source (OT-SES-258, SignalR `AccessTokenProvider`): invoked for every
/// `REFRESH`, never to send the same token twice. After a 409 `stale-credential` the client asks
/// with [forceRefresh] true.
typedef AccessTokenProvider = Future<String> Function(bool forceRefresh);

/// Raised when a `REFRESH` is refused or the token provider repeats a token (OT-SES-258).
final class AuthenticationRefreshFailed implements Exception {
  /// A server `PROBLEM` that refused the refresh.
  const AuthenticationRefreshFailed.problem(this.problem) : message = null;

  /// The provider returned the previous token even after a forced fetch.
  const AuthenticationRefreshFailed.duplicateToken()
    : problem = null,
      message = 'the access token provider returned the same token twice';

  /// The server problem when the refresh was refused on the wire.
  final Problem? problem;

  /// A client-side reason when there is no server problem.
  final String? message;

  @override
  String toString() {
    final problem = this.problem;
    if (problem != null) {
      // OT-SES-404: the text a client composes about a failure holds the status and the code of a protocol problem, and no
      // text of the peer (a `title` is up to 64 KiB of whatever the peer wrote).
      final code = ProblemCodes.protocolCodeOf(problem);
      return code == null
          ? 'AuthenticationRefreshFailed: ${problem.status}'
          : 'AuthenticationRefreshFailed: ${problem.status} $code';
    }
    return 'AuthenticationRefreshFailed: $message';
  }
}

/// The client side of spec/session.md over an abstract duplex session: handshake,
/// [AccessTokenProvider], the refresh schedule of OT-SES-258, and the SignalR-parity events of
/// appendix A.
final class SessionClient {
  /// Builds a client for one duplex session. [options] are validated first.
  ///
  /// A null [tokens] opens an anonymous session (OT-SES-226): `AUTHENTICATE` carries a null token,
  /// no refresh is ever scheduled, and [refreshAuthentication] throws [StateError] without writing a
  /// frame (a `REFRESH` would close the session `protocol-violation`, OT-SES-250). The server must
  /// allow anonymous sessions. Such a session can call only the operations the catalog marks anonymous
  /// (`security.anonymous`, `catalog.md` OT-CAT-120); the server answers every other `OPEN` with 401
  /// `unauthenticated` (OT-SES-316), and the client does not judge that itself.
  factory SessionClient({
    required DuplexSession transport,
    required SessionClientOptions options,
    required AccessTokenProvider? tokens,
  }) {
    options.validate();
    return SessionClient._(transport, options, tokens);
  }

  SessionClient._(this._transport, this._options, this._tokens);

  final DuplexSession _transport;
  final SessionClientOptions _options;
  final AccessTokenProvider? _tokens;
  final _controlWrite = _Mutex();
  final _refreshGate = _Mutex();
  final Completer<void> _abort = Completer<void>();
  final List<void Function(Duration lifetime)> _refreshed = [];
  final List<void Function(Problem? problem)> _refreshFailed = [];
  StreamSubscription<Uint8List>? _datagrams;
  StreamSubscription<DuplexStream>? _accept;
  SessionTimer? _refreshTimer;
  // OT-SES-265: the floor of the automatic refresh. It is held from the moment `AUTHENTICATED` was read and from every `REFRESH`
  // that was sent, for ten seconds on the clock of the options, and a refusal ends it (the backoff of OT-SES-258 applies then).
  // A schedule that comes due while it is held waits for it.
  SessionTimer? _floorTimer;
  bool _floorHolds = false;
  bool _dueBehindFloor = false;
  int _floorGeneration = 0;
  // The REFRESH frames this client has sent: an automatic refresh that waited in the gate behind one is obsolete.
  int _refreshesSent = 0;
  Completer<Duration>? _refreshWait;
  // A REFRESH written and not yet answered (OT-SES-262). The wait ends with the answer or the session, never with
  // the caller: this stays true when a refresh call ends early. A write of the REFRESH that throws stops the client, as dispose does.
  bool _refreshAwaitsAnswer = false;
  String? _lastToken;
  int _refusalCount = 0;
  bool _forceNext = false;
  bool _stopping = false;
  bool _controlEnded = false;
  // True while the refresh whose answer is awaited is the client's own (OT-SES-258), not the application's.
  bool _awaitingAutomatic = false;
  // OT-SES-264: the client ended the session as a lost connection; the failed refresh that carries it is reported once.
  bool _lost = false;
  bool _lostReported = false;
  SessionCloseCode? _localCloseCode;
  // What ended the session when something other than the caller or the peer did: it goes to the waits that end with it.
  Object? _endCause;

  /// The failure that ended the session when the client ended it as a lost connection (OT-SES-264), such as a control stream that
  /// could not be read; null when the caller or the peer ended it. It is what a call that was in flight reports as the cause of
  /// its [SessionCancelled]; it is the failure itself and can hold text of a transport, so a message never repeats it.
  Object? get endCause => _endCause;

  /// Raised when the client reads `REFRESHED` (appendix A `authenticationRefreshed`).
  void onAuthenticationRefreshed(void Function(Duration lifetime) listener) =>
      _refreshed.add(listener);

  /// Raised for a failed refresh: with a [Problem] when a server refused a `REFRESH` (the session goes on; also for a call
  /// of [refreshAuthentication], which fails with its error as well), or, for the client's own schedule (OT-SES-258), when
  /// the token provider failed or the connection was lost under the refresh, which the client reports with a problem it
  /// built itself (OT-SES-412, 503 `token-provider-failed` or `connection-lost`, with nothing of the exception in it). With
  /// null when the session is closed and there is no problem to give: the server answered the `REFRESH` of an automatic
  /// refresh with a `PROBLEM` that the client refuses (a frame that is no problem, a reserved `type`, or a status outside
  /// OT-SES-401), the close has started when the listener runs, and the schedule ends with the session. Each failed attempt
  /// is reported once. A listener that throws does not stop the client: its error goes to the zone.
  void onAuthenticationRefreshFailed(
    void Function(Problem? problem) listener,
  ) => _refreshFailed.add(listener);

  /// The remaining lifetime last read from `AUTHENTICATED` or `REFRESHED`.
  Duration? lifetime;

  /// The close code when the session has closed. A client that ended the session as a lost connection (OT-SES-264) reports
  /// `going-away`, also when its transport has no [LostConnection] and so keeps no close code of its own.
  SessionCloseCode? get closeCode => _localCloseCode ?? _transport.closeCode;

  /// The session codec of the duplex.
  SessionCodecKind get codec => _transport.codec;

  /// The session transport of the duplex.
  SessionTransportKind get transport => _transport.transport;

  /// Writes `HELLO` and `AUTHENTICATE`, reads the server's `HELLO` and `AUTHENTICATED`, and
  /// schedules auto-refresh when it is enabled.
  Future<void> handshake() async {
    _datagrams = _transport.datagrams.listen((_) {
      unawaited(_close(SessionCloseCode.protocolViolation));
    });
    _accept = _transport.acceptStreams().listen((_) {
      unawaited(_close(SessionCloseCode.protocolViolation));
    });
    final hello = FrameBytes.encodePayload(
      FrameType.hello,
      _transport.codec,
      (take) => ProtocolCodec.writeHello(
        _transport.codec,
        Hello(_options.catalogVersion),
        take,
      ),
    );
    await _writeControl(hello);
    final tokens = _tokens;
    final token = tokens == null ? null : await tokens(false);
    final authenticate = _encodeTokenFrame(
      FrameType.authenticate,
      token,
      (take) => ProtocolCodec.writeAuthenticate(
        _transport.codec,
        Authenticate(token),
        take,
      ),
    );
    _lastToken = token;
    await _writeControl(authenticate);
    final serverHello = await _readControl();
    if (serverHello == null || serverHello.type != FrameType.hello) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    final helloValue = ProtocolCodec.readHello(
      _transport.codec,
      serverHello.payload,
    );
    if (helloValue.reason != WireReason.none ||
        helloValue.value == null ||
        !helloValue.value!.isVersionWellFormed) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    if (helloValue.value!.major !=
        CatalogVersion.major(_options.catalogVersion)) {
      await _close(SessionCloseCode.versionMismatch);
      return;
    }
    final authenticated = await _readControl();
    if (authenticated == null ||
        authenticated.type != FrameType.authenticated) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    final authValue = ProtocolCodec.readAuthenticated(
      _transport.codec,
      authenticated.payload,
    );
    if (authValue.reason != WireReason.none ||
        authValue.value == null ||
        !RefreshSchedule.canSchedule(authValue.value!.expiresInMicroseconds)) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    _holdFloor();
    _applyLifetime(authValue.value!.expiresInMicroseconds);
    unawaited(_controlLoop());
  }

  /// Sends one `REFRESH` and waits for `REFRESHED` (appendix A `refreshAuthentication()`).
  ///
  /// Throws [AuthenticationRefreshFailed] when the server refuses the refresh or the token provider
  /// returns the same token twice, and [SessionCancelled] when the session has ended or ends
  /// before `REFRESHED` arrives (a close by the server, a close by this client, [dispose], an answer that the client refuses
  /// and closes the session for, or a control stream that cannot be written: the client then ends the session as a lost
  /// connection, OT-SES-264). The failure of the token provider is that failure, not a report.
  /// Throws [StateError] in an anonymous session (no token provider), without writing a frame.
  Future<Duration> refreshAuthentication() =>
      _refreshGate.run(() => _refresh(automatic: false));

  Future<Duration> _refresh({required bool automatic}) async {
    if (_tokens == null) {
      throw StateError(
        'An anonymous session cannot be refreshed (OT-SES-250): there is no token provider.',
      );
    }
    // The close code is set when a close starts; the control loop sees the end some turns later, and how many is the
    // scheduler's business, so a transport that has closed is as ended as a control loop that has stopped.
    if (_controlEnded || _isEnded) {
      throw SessionCancelled(cause: _endCause);
    }
    final wait = Completer<Duration>();
    _refreshWait = wait;
    _awaitingAutomatic = automatic;
    // The session can end while the token is fetched or the frame is written, before the wait is
    // awaited below: that error is then delivered to the awaiting caller, not left unhandled.
    wait.future.ignore();
    try {
      await _sendRefresh(automatic: automatic);
      return await wait.future;
    } finally {
      if (identical(_refreshWait, wait)) {
        _refreshWait = null;
        _awaitingAutomatic = false;
      }
    }
  }

  /// Whether the client stopped or the transport closed: what a failure of the transport is then the consequence of.
  bool get _isEnded =>
      _stopping || _abort.isCompleted || _transport.closeCode != null;

  /// Opens a call and writes its `OPEN` (OT-SES-300).
  ///
  /// A session that ended (the client stopped, the transport closed, or the client ended it as a lost connection,
  /// OT-SES-264) opens no stream: the call fails at once with [SessionCancelled] and writes nothing.
  Future<DuplexStream> openCall(Open open) async {
    if (_lost || _isEnded) {
      throw SessionCancelled(cause: _endCause);
    }
    final stream = await _transport.openStream();
    final bytes = FrameBytes.encodePayload(
      FrameType.open,
      _transport.codec,
      (take) => ProtocolCodec.writeOpen(_transport.codec, open, take),
    );
    await stream.write(bytes);
    return stream;
  }

  /// Opens `<hub>/client`, writes `END`, finishes the client direction (OT-SES-330), and reads the
  /// server's pushes (OT-SES-610).
  ///
  /// [pushOperations] are the `push` keys of that hub. Any other `PUSH` resets `frame-error`.
  Future<SessionClientChannel> openClientChannel(
    String operationKey,
    Set<String> pushOperations,
  ) async {
    final stream = await openCall(Open(operationKey, const []));
    await stream.write(FrameBytes.encode(SessionFrame.end));
    await stream.finish();
    return SessionClientChannel(
      stream: stream,
      codec: _transport.codec,
      transport: _transport.transport,
      pushOperations: pushOperations,
    );
  }

  /// Stops the client loops and timers. Pending control reads complete so dispose cannot hang.
  Future<void> dispose() async {
    _stopping = true;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _releaseFloor();
    if (!_abort.isCompleted) {
      _abort.complete();
    }
    _transport.cancelPending();
    await _datagrams?.cancel();
    await _accept?.cancel();
    _endRefreshWait();
  }

  /// A refresh that waits for `REFRESHED` ends with the session: it never gets one.
  void _endRefreshWait() {
    final wait = _refreshWait;
    if (wait != null && !wait.isCompleted) {
      wait.completeError(SessionCancelled(cause: _endCause));
    }
  }

  Future<void> _controlLoop() async {
    try {
      await _readControlFrames();
    } on SessionCancelled catch (cancelled) {
      // A close of the client that its transport failed (`_close`) stopped the client: the loop ends with it, and a refresh
      // that waits learns what ended it.
      _endCause ??= cancelled.cause;
    } finally {
      _controlEnded = true;
      _refreshTimer?.cancel();
      _refreshTimer = null;
      _releaseFloor();
      _endRefreshWait();
    }
  }

  Future<void> _readControlFrames() async {
    while (!_stopping && _transport.closeCode == null) {
      final SessionFrame? frame;
      try {
        frame = await _readControl();
      } on SessionCancelled {
        return;
      }
      if (frame == null) {
        if (!_stopping && _transport.closeCode == null) {
          await _close(SessionCloseCode.protocolViolation);
        }
        return;
      }
      switch (frame.type) {
        case FrameType.refreshed || FrameType.problem
            when !_refreshAwaitsAnswer:
          // OT-SES-262: it answers no REFRESH. Refused, and acted on in no way.
          await _close(SessionCloseCode.protocolViolation);
          return;
        case FrameType.refreshed:
          _refreshAwaitsAnswer = false;
          await _handleRefreshed(frame);
        case FrameType.problem:
          _refreshAwaitsAnswer = false;
          await _handleRefreshProblem(frame);
        case FrameType.drain:
          break;
        default:
          await _close(SessionCloseCode.protocolViolation);
          return;
      }
    }
  }

  Future<void> _handleRefreshed(SessionFrame frame) async {
    final refreshed = ProtocolCodec.readRefreshed(
      _transport.codec,
      frame.payload,
    );
    if (refreshed.reason != WireReason.none ||
        refreshed.value == null ||
        !RefreshSchedule.canSchedule(refreshed.value!.expiresInMicroseconds)) {
      await _close(SessionCloseCode.protocolViolation);
      return;
    }
    _refusalCount = 0;
    _forceNext = false;
    _applyLifetime(refreshed.value!.expiresInMicroseconds);
    final next = Duration(microseconds: refreshed.value!.expiresInMicroseconds);
    for (final listener in List.of(_refreshed)) {
      _notify(() => listener(next));
    }
    final wait = _refreshWait;
    if (wait != null && !wait.isCompleted) {
      wait.complete(next);
    }
  }

  Future<void> _handleRefreshProblem(SessionFrame frame) async {
    final problem = ProtocolCodec.readProblem(_transport.codec, frame.payload);
    // A frame that does not read, a status outside OT-SES-401 and a `type` that OT-SES-412 reserves (the reader refuses it
    // with `range`) close the session. An automatic refresh that this ends reports the failed attempt once, with the closed
    // session and no problem.
    final refused =
        problem.reason != WireReason.none ||
        problem.value == null ||
        !problem.value!.hasAllowedStatus;
    if (refused) {
      // The close starts first, so a listener sees the closed session (OT-SES-412).
      final closing = _close(SessionCloseCode.protocolViolation);
      if (_awaitingAutomatic) {
        _reportRefreshFailed(null);
      }
      await closing;
      return;
    }
    final value = problem.value!;
    // After any refusal the floor is released: a retryable refusal uses backoff (OT-SES-265), and `subject-changed` ends the schedule.
    _releaseFloor();
    if (value.title == 'stale-credential') {
      _forceNext = true;
    }
    if (value.title != 'subject-changed') {
      _refusalCount++;
      if (_options.enableAutoRefresh && _tokens != null) {
        _schedule(RefreshSchedule.backoff(_refusalCount));
      }
    }
    _reportRefreshFailed(value);
    final wait = _refreshWait;
    if (wait != null && !wait.isCompleted) {
      wait.completeError(AuthenticationRefreshFailed.problem(value));
    }
  }

  void _reportRefreshFailed(Problem? problem) {
    for (final listener in List.of(_refreshFailed)) {
      _notify(() => listener(problem));
    }
  }

  /// Calls a listener of the application. What it throws is the application's: it goes to the zone, loud, and never stops the
  /// client (the control loop, the schedule) that called it.
  void _notify(void Function() listener) {
    try {
      listener();
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  void _applyLifetime(int microseconds) {
    lifetime = Duration(microseconds: microseconds);
    if (_options.enableAutoRefresh && _tokens != null) {
      _schedule(
        RefreshSchedule.delay(lifetime!, _options.refreshBeforeExpiration),
      );
    }
  }

  void _schedule(Duration delay) {
    if (_isEnded || _controlEnded) {
      return;
    }
    _refreshTimer?.cancel();
    _dueBehindFloor = false;
    final due = delay < Duration.zero ? Duration.zero : delay;
    _refreshTimer = _options.clock.schedule(due, () {
      if (_isEnded || _controlEnded) {
        return;
      }
      unawaited(_autoRefresh());
    });
  }

  /// Holds the floor of OT-SES-265 for ten seconds from now.
  void _holdFloor() {
    if (!_options.enableAutoRefresh ||
        _tokens == null ||
        _isEnded ||
        _controlEnded) {
      return;
    }
    _floorTimer?.cancel();
    final generation = ++_floorGeneration;
    _floorHolds = true;
    _floorTimer = _options.clock.schedule(
      const Duration(seconds: SessionLimits.refreshFloorSeconds),
      () {
        if (_isEnded || _controlEnded || generation != _floorGeneration) {
          return;
        }
        _floorHolds = false;
        if (_dueBehindFloor) {
          _dueBehindFloor = false;
          unawaited(_autoRefresh());
        }
      },
    );
  }

  void _releaseFloor() {
    _floorGeneration++;
    _floorTimer?.cancel();
    _floorTimer = null;
    _floorHolds = false;
    _dueBehindFloor = false;
  }

  Future<void> _autoRefresh() async {
    final requestedAfter = _refreshesSent;
    try {
      await _refreshGate.run(() async {
        // Judged here, once this refresh owns the gate. A REFRESH that was sent while it waited (the application's own) has been
        // answered by now, and the answer set the next moment: this one is not owed any more (OT-SES-258).
        if (_refreshesSent != requestedAfter) {
          return Duration.zero;
        }
        // OT-SES-265: the floor holds from AUTHENTICATED or from the previous REFRESH; the refresh waits for it.
        if (_floorHolds) {
          _dueBehindFloor = true;
          return Duration.zero;
        }
        return _refresh(automatic: true);
      });
    } on SessionCancelled {
      // OT-SES-264: an automatic refresh that met a lost connection reports the failed attempt once, with the problem the
      // client built itself, and the closed session is the report after it.
      if (_lost && !_lostReported) {
        _lostReported = true;
        _reportRefreshFailed(ProblemCodes.create(503, 'connection-lost'));
      }
    } on AuthenticationRefreshFailed {
      // Reported when the answer was read: the refusal of a server (and its backoff) or an answer that closed the session.
    } on _TokenProviderFailed {
      // Reported, counted and scheduled again when it failed (OT-SES-263).
    }
  }

  /// The token of the next `REFRESH`. The provider of an automatic refresh that throws, or gives no token, or gives a token
  /// that was sent already, has failed that attempt (OT-SES-263): nothing is written, it is counted with the refusals,
  /// reported once as 503 `token-provider-failed` (nothing of the failure is in it), and tried again on the schedule of
  /// OT-SES-258.
  Future<(String, Uint8List)> _nextToken({required bool automatic}) async {
    final tokens = _tokens!;
    try {
      var token = await tokens(_forceNext);
      if (token.isEmpty) {
        throw StateError('the access token provider returned no token');
      }
      if (token == _lastToken) {
        token = await tokens(true);
        if (token.isEmpty) {
          throw StateError('the access token provider returned no token');
        }
        if (token == _lastToken) {
          throw const AuthenticationRefreshFailed.duplicateToken();
        }
      }
      // The frame is made here, inside the guard: a token that is malformed, exceeds 8,192 UTF-8 bytes, or expands past
      // `SessionLimits.controlPayload` (16,384 bytes) when encoded (e.g. JSON escaping) fails that attempt as any other
      // failure of the provider (OT-SES-263), without writing to the wire or leaking token bytes.
      final refresh = _encodeTokenFrame(
        FrameType.refresh,
        token,
        (take) =>
            ProtocolCodec.writeRefresh(_transport.codec, Refresh(token), take),
      );
      return (token, refresh);
    } on Object catch (error, stackTrace) {
      if (!automatic) {
        rethrow;
      }
      if (_isEnded) {
        // The session ended while the provider ran: the failure is the end of an attempt that no one waits for, and nothing
        // is reported of it (a lost connection reports its own, OT-SES-264).
        Error.throwWithStackTrace(SessionCancelled(cause: error), stackTrace);
      }
      _refusalCount++;
      // After a failure the backoff applies and not the floor (OT-SES-265).
      _releaseFloor();
      _schedule(RefreshSchedule.backoff(_refusalCount));
      _reportRefreshFailed(ProblemCodes.create(503, 'token-provider-failed'));
      throw const _TokenProviderFailed();
    }
  }

  Future<void> _sendRefresh({required bool automatic}) async {
    final (token, refresh) = await _nextToken(automatic: automatic);
    // The session can end while the provider runs: no REFRESH goes out then.
    if (_isEnded) {
      throw SessionCancelled(cause: _endCause);
    }
    _lastToken = token;
    // This REFRESH is the one the schedule was waiting for, or it replaces that schedule: its answer sets the next one (a lifetime,
    // or the backoff of a refusal), and a refusal that ends the schedule (`subject-changed`) leaves none. An automatic refresh that
    // waited for the floor is not owed any more (OT-SES-258, OT-SES-263).
    _refreshTimer?.cancel();
    _dueBehindFloor = false;
    _refreshesSent++;
    // OT-SES-265: no automatic REFRESH sooner than ten seconds after this one, unless it is refused.
    _holdFloor();
    // Set before the write: the answer can be read before the write's future completes.
    _refreshAwaitsAnswer = true;
    // A control stream that cannot be written ends the session as a lost connection (OT-SES-264): `_writeControl` does, and
    // the caller is told the session has ended; the error of the transport is not the answer to a refresh.
    await _writeControl(refresh);
  }

  static const String _invalidTokenMessage =
      'the access token provider returned a malformed or oversized token';

  Uint8List _encodeTokenFrame(
    FrameType type,
    String? token,
    WireReason Function(void Function(Uint8List bytes) take) write,
  ) {
    if (token != null && !ProtocolText.isTokenWellFormed(token)) {
      throw StateError(_invalidTokenMessage);
    }
    return FrameBytes.encodePayload(
      type,
      _transport.codec,
      (take) => write((bytes) {
        if (bytes.length > SessionLimits.controlPayload) {
          throw StateError(_invalidTokenMessage);
        }
        take(bytes);
      }),
    );
  }

  /// Writes one frame of the control stream. A write that fails is a failure of this client's own transport, so it ends
  /// the session as a lost connection and fails with [SessionCancelled] (OT-SES-264); one that fails because the client
  /// stopped or the session closed is that end.
  Future<void> _writeControl(Uint8List frame) async {
    try {
      await _controlWrite.run(() => _transport.control.write(frame));
    } on SessionCancelled {
      rethrow;
    } on Object catch (error, stackTrace) {
      if (_isEnded) {
        await dispose();
      } else if (_transport.control.peerReset != null) {
        // The server reset or stopped the control stream (OT-SES-201): the failure of the write is the answer of the server,
        // not a failure of this client's transport.
        await _close(SessionCloseCode.protocolViolation);
      } else {
        await _endAsLostConnection(error);
      }
      Error.throwWithStackTrace(SessionCancelled(cause: error), stackTrace);
    }
  }

  /// OT-SES-264: the client's transport lost the control stream, or a write of it failed. The session ends as a lost
  /// connection: the transport closes its side with no session close code and reports `going-away` (a transport that is no
  /// [LostConnection] is stopped with `cancelPending`, and the client reports `going-away` itself), every wait that had not
  /// ended fails, and a call opened afterwards fails at once.
  Future<void> _endAsLostConnection(Object cause) async {
    if (_lost) {
      return;
    }
    _lost = true;
    _localCloseCode = SessionCloseCode.goingAway;
    _endCause = cause;
    try {
      if (_transport case final LostConnection lost) {
        lost.loseConnection();
      }
    } on Object catch (error, stackTrace) {
      // The transport could not end its side: the client stops all the same. The cause of the end is what made the client end
      // the session; the failure of the transport to say so is loud, in the zone, and is not swallowed.
      Zone.current.handleUncaughtError(error, stackTrace);
    }
    await dispose();
  }

  Future<SessionFrame?> _readControl() async {
    final read = _transport.control.read();
    final Object? winner;
    try {
      winner = await Future.any<Object?>([
        _abort.future.then<Object?>((_) => const _AbortMark()),
        read.then<Object?>((value) => value ?? const _EmptyRead()),
      ]);
    } on Object catch (error, stackTrace) {
      // The read of the control stream failed (a reset or a FIN of the server is a null read, not an error): the transport
      // of this client lost the stream (OT-SES-264), unless the client stopped or the session closed, which is that end.
      if (!_isEnded) {
        await _endAsLostConnection(error);
      }
      Error.throwWithStackTrace(SessionCancelled(cause: error), stackTrace);
    }
    // A frame that was read in the turn the client stopped is not acted on, whichever future won the race.
    if (winner is _AbortMark || _abort.isCompleted) {
      throw const SessionCancelled();
    }
    if (winner is _EmptyRead) {
      return null;
    }
    final raw = winner as Uint8List;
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

  /// Closes the session with [code]. A transport that fails to close (the browser binding does, when it cannot tear a
  /// stream down) has not ended the session as the client meant: the client stops, as [dispose] does, and fails with
  /// [SessionCancelled] that holds the failure, so a handshake or the control loop that awaits this close gets the end it
  /// meant and not an error of the transport; the control loop hands the cause to a refresh that waits. The two sites that
  /// do not await it ([handshake] listens for a datagram and a stream of the server) leave the failure to the zone: no one is
  /// waiting for it there, and it is not swallowed.
  Future<void> _close(SessionCloseCode code) async {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _releaseFloor();
    if (!_abort.isCompleted) {
      _abort.complete();
    }
    try {
      await _transport.close(code);
    } on Object catch (error, stackTrace) {
      // The cause is known before the waits end, so a refresh that waits gets it too.
      _endCause ??= error;
      await dispose();
      Error.throwWithStackTrace(SessionCancelled(cause: error), stackTrace);
    }
  }
}

/// The token provider of an automatic refresh failed that attempt: reported, counted and scheduled again (OT-SES-263).
final class _TokenProviderFailed implements Exception {
  const _TokenProviderFailed();
}

final class _AbortMark {
  const _AbortMark();
}

final class _EmptyRead {
  const _EmptyRead();
}

final class _Mutex {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() body) {
    final previous = _tail;
    final current = Completer<void>();
    _tail = current.future;
    return previous.then((_) => body()).whenComplete(current.complete);
  }
}
