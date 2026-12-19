import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'desk_catalog.dart';
import 'fake_clock.dart';
import 'fixture_validator.dart';

/// Yields so session tasks scheduled as microtasks can run.
Future<void> pump() => Future<void>.delayed(Duration.zero);

/// The catalog item id of the desk `get` operation.
final UuidValue itemId = UuidValue.fromString(
  '0b9e3f2a-4c1d-4e8f-9a7b-1c2d3e4f5a6b',
);

/// The clock origin of the session tests.
final DateTime harnessStart = DateTime.utc(2026);

/// An [OperationHandler] tests can hold and inspect.
final class ScriptableHandler implements OperationHandler {
  /// Completes when [handle] is entered.
  final Completer<void> entered = Completer<void>();

  /// Holds keyed by operation path.
  final Map<String, Completer<void>> holds = {};

  /// The principal of the last accepted call.
  SessionPrincipal? lastPrincipal;

  /// Payload text of `v1/items/get/{id}`.
  String itemText = 'first';

  @override
  Future<void> handle(OperationCall operation) async {
    lastPrincipal = operation.principal;
    if (!entered.isCompleted) {
      entered.complete();
    }
    final hold = holds[operation.operation.key];
    if (hold != null) {
      await Future.any([hold.future, operation.cancellation]);
    }
    if (operation.isCancelled) {
      return;
    }
    if (operation.operation.key == 'v1/public/welcome') {
      await operation.writeMessage(_stringPayload(operation.codec, 'welcome'));
      await operation.writeEnd();
      return;
    }
    if (operation.operation.key == 'v1/items/get/{id}') {
      final id = (operation.open.parameters[0].value as UuidSlotValue).value;
      Uint8List? payload;
      final reason = ProtocolCodec.writeItem(
        operation.codec,
        id,
        itemText,
        (bytes) => payload = bytes,
      );
      expect(reason, WireReason.none);
      await operation.writeMessage(payload!);
      await operation.writeEnd();
      return;
    }
    if (operation.operation.key == 'v1/items/watch/{id}') {
      Uint8List? payload;
      final reason = ProtocolCodec.writeTick(
        operation.codec,
        7,
        (bytes) => payload = bytes,
      );
      expect(reason, WireReason.none);
      await operation.writeMessage(payload!);
      await operation.writeEnd();
      return;
    }
    await operation.writeEnd();
  }
}

Uint8List _stringPayload(SessionCodecKind codec, String text) {
  switch (codec) {
    case SessionCodecKind.json:
      final writer = JsonWriter();
      expect(writer.writeString(text), WireReason.none);
      return writer.toBytes();
    case SessionCodecKind.messagePack:
      final writer = MessagePackWriter();
      expect(writer.writeString(text), WireReason.none);
      return writer.toBytes();
  }
}

/// A handler that keeps writing until cancelled, for OT-SES-253 / B4.
final class WritingHandler implements OperationHandler {
  /// Completes when the first write has been issued.
  final Completer<void> started = Completer<void>();

  /// Writes that ran after [OperationCall.isCancelled] became true.
  int writesAfterCancel = 0;

  @override
  Future<void> handle(OperationCall operation) async {
    var i = 0;
    while (!operation.isCancelled) {
      Uint8List? payload;
      ProtocolCodec.writeTick(operation.codec, i, (bytes) => payload = bytes);
      try {
        await operation.writeMessage(payload!);
      } on SessionCancelled {
        return;
      }
      if (operation.isCancelled) {
        writesAfterCancel++;
        return;
      }
      if (!started.isCompleted) {
        started.complete();
      }
      i++;
      await pump();
    }
  }
}

/// In-memory client and server for spec/session.md tests.
final class SessionHarness {
  SessionHarness._(this.time, this.duplex, this.server, this.handler);

  /// The injectable clock.
  final FakeSessionClock time;

  /// The paired transports.
  final MemoryDuplexPair duplex;

  /// The server under test.
  final SessionServer server;

  /// The operation handler.
  final ScriptableHandler handler;

  /// Starts a server that is waiting for `HELLO`.
  static SessionHarness startReady({
    RefreshPolicy? policy,
    Future<void>? holdAuthentication,
    SessionTransportKind transport = SessionTransportKind.webTransport,
    SessionCodecKind codec = SessionCodecKind.messagePack,
    void Function(SessionPrincipal principal)? onCredentialRefreshed,
    void Function(Object error, StackTrace stackTrace)? onHostFault,
    bool allowAnonymous = false,
    CredentialValidator? validator,
    OperationHandler? handler,
    bool withoutHandler = false,
    int sessionBufferBytes = SessionLimits.sessionBufferedBytes,
    int maxSessions = 1,
    Duration? terminalWriteDeadline,
    Duration? rejudgeDeadline,
    Duration? maximumCredentialLifetime,
    OperationCatalog? catalog,
    Duration idleTimeout = const Duration(
      seconds: SessionLimits.idleTimeoutSeconds,
    ),
    Duration keepAliveInterval = const Duration(
      seconds: SessionLimits.keepAliveIntervalSeconds,
    ),
  }) {
    final harness = create(
      policy: policy,
      holdAuthentication: holdAuthentication,
      transport: transport,
      codec: codec,
      onCredentialRefreshed: onCredentialRefreshed,
      onHostFault: onHostFault,
      allowAnonymous: allowAnonymous,
      validator: validator,
      handler: handler,
      withoutHandler: withoutHandler,
      sessionBufferBytes: sessionBufferBytes,
      maxSessions: maxSessions,
      terminalWriteDeadline: terminalWriteDeadline,
      rejudgeDeadline: rejudgeDeadline,
      maximumCredentialLifetime: maximumCredentialLifetime,
      catalog: catalog,
      idleTimeout: idleTimeout,
      keepAliveInterval: keepAliveInterval,
    );
    harness.server.start();
    return harness;
  }

  /// Builds a harness without starting [SessionServer.run].
  ///
  /// [wrapServer] wraps the server side of the pair, for a test that observes what the server does
  /// with its transport.
  static SessionHarness create({
    DuplexSession Function(DuplexSession server)? wrapServer,
    RefreshPolicy? policy,
    Future<void>? holdAuthentication,
    SessionTransportKind transport = SessionTransportKind.webTransport,
    SessionCodecKind codec = SessionCodecKind.messagePack,
    void Function(SessionPrincipal principal)? onCredentialRefreshed,
    void Function(Object error, StackTrace stackTrace)? onHostFault,
    bool allowAnonymous = false,
    CredentialValidator? validator,
    OperationHandler? handler,
    bool withoutHandler = false,
    int sessionBufferBytes = SessionLimits.sessionBufferedBytes,
    int maxSessions = 1,
    Duration? terminalWriteDeadline,
    Duration? rejudgeDeadline,
    Duration? maximumCredentialLifetime,
    OperationCatalog? catalog,
    Duration idleTimeout = const Duration(
      seconds: SessionLimits.idleTimeoutSeconds,
    ),
    Duration keepAliveInterval = const Duration(
      seconds: SessionLimits.keepAliveIntervalSeconds,
    ),
  }) {
    final time = FakeSessionClock(harnessStart);
    final duplex = MemoryDuplexPair(transport: transport, codec: codec);
    final script = handler is ScriptableHandler ? handler : ScriptableHandler();
    final options = SessionOptions(
      maxSessions: maxSessions,
      clock: time,
      terminalWriteDeadline:
          terminalWriteDeadline ??
          const Duration(seconds: SessionLimits.terminalWriteDeadlineSeconds),
      rejudgeDeadline:
          rejudgeDeadline ??
          const Duration(seconds: SessionLimits.rejudgeDeadlineSeconds),
      maximumCredentialLifetime:
          maximumCredentialLifetime ??
          const Duration(hours: SessionLimits.maximumCredentialLifetimeHours),
      refreshPolicy: policy ?? DefaultRefreshPolicy.instance,
      holdAuthentication: holdAuthentication,
      onCredentialRefreshed: onCredentialRefreshed,
      onHostFault: onHostFault,
      sessionBufferBytes: sessionBufferBytes,
      allowAnonymous: allowAnonymous,
      idleTimeout: idleTimeout,
      keepAliveInterval: keepAliveInterval,
    );
    final server = SessionServer(
      transport: wrapServer == null ? duplex.server : wrapServer(duplex.server),
      options: options,
      validator: validator ?? FixtureValidator(),
      catalog: catalog ?? DeskCatalog(),
      handler: withoutHandler ? null : handler ?? script,
    );
    return SessionHarness._(time, duplex, server, script);
  }

  /// Writes `HELLO`.
  Future<void> writeHello({String version = '2.1'}) => writeControlPayload(
    FrameType.hello,
    (take) =>
        ProtocolCodec.writeHello(duplex.client.codec, Hello(version), take),
  );

  /// Writes `AUTHENTICATE`.
  Future<void> writeAuthenticate(String? token) => writeControlPayload(
    FrameType.authenticate,
    (take) => ProtocolCodec.writeAuthenticate(
      duplex.client.codec,
      Authenticate(token),
      take,
    ),
  );

  /// Writes `REFRESH`.
  Future<void> writeRefresh(String token) => writeControlPayload(
    FrameType.refresh,
    (take) =>
        ProtocolCodec.writeRefresh(duplex.client.codec, Refresh(token), take),
  );

  /// Completes the handshake and returns `AUTHENTICATED`. A null [token] is an anonymous session.
  Future<SessionFrame> handshake({String? token = 'member'}) async {
    await writeHello();
    await writeAuthenticate(token);
    final hello = await readControl();
    expect(hello?.type, FrameType.hello, reason: 'expected HELLO');
    final authenticated = await readControl();
    expect(
      authenticated?.type,
      FrameType.authenticated,
      reason: 'expected AUTHENTICATED',
    );
    // OT-SES-223: the server is ready from the moment it hands `AUTHENTICATED` to the transport;
    // one yield of the event loop lets the handshake task enter its control loop.
    await pump();
    expect(server.isReady, isTrue, reason: 'server is not ready');
    return authenticated!;
  }

  /// Decodes an `AUTHENTICATED` payload.
  Authenticated readAuthenticated(SessionFrame frame) {
    final value = ProtocolCodec.readAuthenticated(
      duplex.client.codec,
      frame.payload,
    );
    expect(value.reason, WireReason.none);
    return value.value!;
  }

  /// Decodes a `REFRESHED` payload.
  Refreshed readRefreshed(SessionFrame frame) {
    final value = ProtocolCodec.readRefreshed(
      duplex.client.codec,
      frame.payload,
    );
    expect(value.reason, WireReason.none);
    return value.value!;
  }

  /// Decodes a `PROBLEM` payload.
  Problem readProblem(SessionFrame frame) {
    final value = ProtocolCodec.readProblem(duplex.client.codec, frame.payload);
    expect(value.reason, WireReason.none);
    return value.value!;
  }

  /// Opens an operation stream and writes `OPEN`.
  Future<DuplexStream> openOperation(
    String operation, [
    List<OpenParameter> parameters = const [],
  ]) async {
    final stream = await duplex.client.openStream();
    await writeOpen(stream, operation, parameters);
    return stream;
  }

  /// Writes `OPEN` on [stream], which the client has already opened.
  Future<void> writeOpen(
    DuplexStream stream,
    String operation, [
    List<OpenParameter> parameters = const [],
  ]) => stream.write(
    FrameBytes.encodePayload(
      FrameType.open,
      duplex.client.codec,
      (take) => ProtocolCodec.writeOpen(
        duplex.client.codec,
        Open(operation, parameters),
        take,
      ),
    ),
  );

  /// Opens `v1/items/get/{id}`.
  Future<DuplexStream> openGet() => openOperation('v1/items/get/{id}', [
    OpenParameter('id', UuidSlotValue(itemId)),
  ]);

  /// Writes `END` on [stream].
  Future<void> writeEnd(DuplexStream stream) =>
      stream.write(FrameBytes.encode(SessionFrame.end));

  /// Reads one frame from an operation stream.
  Future<SessionFrame?> readStream(DuplexStream stream) async {
    final raw = await stream.read().timeout(const Duration(seconds: 2));
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final decoded = FrameCodec.tryRead(
      raw,
      duplex.client.transport,
      SessionLimits.messagePayload,
    );
    expect(decoded.reason, FrameReason.none, reason: decoded.reason.code);
    return decoded.frame;
  }

  /// Waits until [stream] is reset with [code].
  Future<void> waitPeerReset(DuplexStream stream, StreamResetCode code) async {
    await stream.read().timeout(const Duration(seconds: 2));
    expect(stream.peerReset, code);
  }

  /// Encodes a control payload and writes it on the client control stream.
  Future<void> writeControlPayload(
    FrameType type,
    WireReason Function(void Function(Uint8List bytes) take) write,
  ) => duplex.client.control.write(
    FrameBytes.encodePayload(type, duplex.client.codec, write),
  );

  /// Writes a raw control frame.
  Future<void> writeControlFrame(SessionFrame frame) =>
      duplex.client.control.write(FrameBytes.encode(frame));

  /// Reads one control frame from the server.
  Future<SessionFrame?> readControl() async {
    final raw = await duplex.client.control.read().timeout(
      const Duration(seconds: 2),
    );
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final decoded = FrameCodec.tryRead(
      raw,
      duplex.client.transport,
      SessionLimits.messagePayload,
    );
    expect(decoded.reason, FrameReason.none, reason: decoded.reason.code);
    return decoded.frame;
  }

  /// Waits until the server closes with [code].
  Future<void> waitClosed(SessionCloseCode code) async {
    await duplex.server.whenClosed.timeout(const Duration(seconds: 2));
    final got = server.closeCode ?? duplex.server.closeCode;
    expect(got, code, reason: 'close ${got?.reason}');
  }

  /// Stops the server.
  Future<void> dispose() => server.dispose();
}

/// A [RefreshPolicy] that always refuses.
final class RefuseRefreshPolicy implements RefreshPolicy {
  @override
  bool accept(SessionPrincipal previous, SessionPrincipal incoming) => false;
}

/// A validator that never completes [validate].
final class HangingValidator implements CredentialValidator {
  @override
  Future<CredentialValidation> validate(String? token, DateTime now) =>
      Completer<CredentialValidation>().future;
}

/// A [FixtureValidator] that does not return for [stallToken] until [release], and does not
/// observe cancellation: the validator of `stall-validation` in the scenario README.
final class StallingValidator implements CredentialValidator {
  /// Stalls the validation of [stallToken].
  StallingValidator(this.stallToken);

  /// The token whose validation does not return.
  final String stallToken;

  final FixtureValidator _inner = FixtureValidator();
  final Completer<CredentialValidation> _stalled =
      Completer<CredentialValidation>();

  /// Completes when the stalled validation has been entered.
  final Completer<void> started = Completer<void>();

  /// Completes the stalled validation after the session closed, with the fixture result of
  /// [stallToken] or with [error]. The stall is that one validation only
  /// (`stall-validation` in the scenario README).
  void release({Object? error}) {
    if (error != null) {
      _stalled.completeError(error);
      return;
    }
    unawaited(
      _inner.validate(stallToken, harnessStart).then(_stalled.complete),
    );
  }

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) {
    if (token != stallToken) {
      return _inner.validate(token, now);
    }
    if (!started.isCompleted) {
      started.complete();
    }
    return _stalled.future;
  }
}

/// A validator that throws.
final class ThrowingValidator implements CredentialValidator {
  @override
  Future<CredentialValidation> validate(String? token, DateTime now) =>
      throw StateError('validator failed');
}
