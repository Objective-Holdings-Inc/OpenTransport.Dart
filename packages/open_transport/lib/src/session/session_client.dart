// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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
import 'open.dart';
import 'problem.dart';
import 'protocol_codec.dart';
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
      return 'AuthenticationRefreshFailed: ${problem.title}';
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
  final List<void Function(Problem problem)> _refreshFailed = [];
  StreamSubscription<Uint8List>? _datagrams;
  StreamSubscription<DuplexStream>? _accept;
  SessionTimer? _refreshTimer;
  Completer<Duration>? _refreshWait;
  // A REFRESH written and not yet answered (OT-SES-262). The wait ends with the answer or the session, never with
  // the caller: this stays true when a refresh call ends early. A write of the REFRESH that throws stops the client, as dispose does.
  bool _refreshAwaitsAnswer = false;
  String? _lastToken;
  int _refusalCount = 0;
  bool _forceNext = false;
  bool _stopping = false;
  bool _controlEnded = false;

  /// Raised when the client reads `REFRESHED` (appendix A `authenticationRefreshed`).
  void onAuthenticationRefreshed(void Function(Duration lifetime) listener) =>
      _refreshed.add(listener);

  /// Raised when the client reads a `PROBLEM` that refuses a `REFRESH`.
  void onAuthenticationRefreshFailed(void Function(Problem problem) listener) =>
      _refreshFailed.add(listener);

  /// The remaining lifetime last read from `AUTHENTICATED` or `REFRESHED`.
  Duration? lifetime;

  /// The close code when the session has closed.
  SessionCloseCode? get closeCode => _transport.closeCode;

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
    _lastToken = token;
    final authenticate = FrameBytes.encodePayload(
      FrameType.authenticate,
      _transport.codec,
      (take) => ProtocolCodec.writeAuthenticate(
        _transport.codec,
        Authenticate(token),
        take,
      ),
    );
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
    _applyLifetime(authValue.value!.expiresInMicroseconds);
    unawaited(_controlLoop());
  }

  /// Sends one `REFRESH` and waits for `REFRESHED` (appendix A `refreshAuthentication()`).
  ///
  /// Throws [AuthenticationRefreshFailed] when the server refuses the refresh or the token provider
  /// returns the same token twice, and [SessionCancelled] when the session has ended or ends
  /// before `REFRESHED` arrives (a close by the server, a close by this client, [dispose], or a
  /// control stream that cannot be written: the client then stops, as [dispose] does, and the
  /// transport is the host's to close).
  /// Throws [StateError] in an anonymous session (no token provider), without writing a frame.
  Future<Duration> refreshAuthentication() => _refreshGate.run(() async {
    if (_tokens == null) {
      throw StateError(
        'An anonymous session cannot be refreshed (OT-SES-250): there is no token provider.',
      );
    }
    // The close code is set when a close starts; the control loop sees the end some turns later, and how many is the
    // scheduler's business, so a transport that has closed is as ended as a control loop that has stopped.
    if (_controlEnded ||
        _stopping ||
        _abort.isCompleted ||
        _transport.closeCode != null) {
      throw const SessionCancelled();
    }
    final wait = Completer<Duration>();
    _refreshWait = wait;
    // The session can end while the token is fetched or the frame is written, before the wait is
    // awaited below: that error is then delivered to the awaiting caller, not left unhandled.
    wait.future.ignore();
    try {
      await _sendRefresh();
      return await wait.future;
    } finally {
      if (identical(_refreshWait, wait)) {
        _refreshWait = null;
      }
    }
  });

  /// Opens a call and writes its `OPEN` (OT-SES-300).
  Future<DuplexStream> openCall(Open open) async {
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
      wait.completeError(const SessionCancelled());
    }
  }

  Future<void> _controlLoop() async {
    try {
      await _readControlFrames();
    } finally {
      _controlEnded = true;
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
          _handleRefreshed(frame);
        case FrameType.problem:
          _refreshAwaitsAnswer = false;
          _handleRefreshProblem(frame);
        case FrameType.drain:
          break;
        default:
          await _close(SessionCloseCode.protocolViolation);
          return;
      }
    }
  }

  void _handleRefreshed(SessionFrame frame) {
    final refreshed = ProtocolCodec.readRefreshed(
      _transport.codec,
      frame.payload,
    );
    if (refreshed.reason != WireReason.none ||
        refreshed.value == null ||
        !RefreshSchedule.canSchedule(refreshed.value!.expiresInMicroseconds)) {
      unawaited(_close(SessionCloseCode.protocolViolation));
      return;
    }
    _refusalCount = 0;
    _forceNext = false;
    _applyLifetime(refreshed.value!.expiresInMicroseconds);
    final next = Duration(microseconds: refreshed.value!.expiresInMicroseconds);
    for (final listener in _refreshed) {
      listener(next);
    }
    final wait = _refreshWait;
    if (wait != null && !wait.isCompleted) {
      wait.complete(next);
    }
  }

  void _handleRefreshProblem(SessionFrame frame) {
    final problem = ProtocolCodec.readProblem(_transport.codec, frame.payload);
    if (problem.reason != WireReason.none || problem.value == null) {
      unawaited(_close(SessionCloseCode.protocolViolation));
      return;
    }
    final value = problem.value!;
    if (!value.hasAllowedStatus) {
      unawaited(_close(SessionCloseCode.protocolViolation));
      return;
    }
    if (value.title == 'stale-credential') {
      _forceNext = true;
    }
    if (value.title != 'subject-changed') {
      _refusalCount++;
      if (_options.enableAutoRefresh && _tokens != null) {
        _schedule(RefreshSchedule.backoff(_refusalCount));
      }
    }
    for (final listener in _refreshFailed) {
      listener(value);
    }
    final wait = _refreshWait;
    if (wait != null && !wait.isCompleted) {
      wait.completeError(AuthenticationRefreshFailed.problem(value));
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
    if (_stopping || _abort.isCompleted) {
      return;
    }
    _refreshTimer?.cancel();
    final due = delay < Duration.zero ? Duration.zero : delay;
    _refreshTimer = _options.clock.schedule(due, () {
      unawaited(_autoRefresh());
    });
  }

  Future<void> _autoRefresh() async {
    try {
      await refreshAuthentication();
    } on SessionCancelled {
      return;
    } on AuthenticationRefreshFailed {
      return;
    }
  }

  Future<void> _sendRefresh() async {
    final tokens = _tokens!;
    var token = await tokens(_forceNext);
    if (token == _lastToken) {
      token = await tokens(true);
    }
    if (token == _lastToken) {
      throw const AuthenticationRefreshFailed.duplicateToken();
    }
    _lastToken = token;
    final refresh = FrameBytes.encodePayload(
      FrameType.refresh,
      _transport.codec,
      (take) =>
          ProtocolCodec.writeRefresh(_transport.codec, Refresh(token), take),
    );
    // Set before the write: the answer can be read before the write's future completes.
    _refreshAwaitsAnswer = true;
    try {
      await _writeControl(refresh);
    } on Object catch (_, stackTrace) {
      // A control stream that cannot be written is a lost session, and the write may have failed after its
      // bytes left, so an answer can still be queued. The client stops here (loops, timer, waits) and the
      // caller is told the session has ended; the transport's own error is not the answer to a refresh. Every
      // kind of failure of the write counts, `Error`s included: the transports report a lost stream as a
      // `StateError`. The transport itself stays the host's to close.
      await dispose();
      Error.throwWithStackTrace(const SessionCancelled(), stackTrace);
    }
  }

  Future<void> _writeControl(Uint8List frame) =>
      _controlWrite.run(() => _transport.control.write(frame));

  Future<SessionFrame?> _readControl() async {
    final read = _transport.control.read();
    final winner = await Future.any<Object?>([
      _abort.future.then<Object?>((_) => const _AbortMark()),
      read.then<Object?>((value) => value ?? const _EmptyRead()),
    ]);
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

  Future<void> _close(SessionCloseCode code) {
    _refreshTimer?.cancel();
    if (!_abort.isCompleted) {
      _abort.complete();
    }
    return _transport.close(code);
  }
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
