@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// OT-SES-262: the client refuses a `REFRESHED` or a control `PROBLEM` that answers no `REFRESH` of its own, and acts on
/// nothing (the five client scenarios of `refresh.json`; issue 53).
void main() {
  for (final transport in SessionTransportKind.values) {
    group('OT-SES-262 on ${transport.name}', () {
      test('client-unsolicited-refreshed', () async {
        final rig = await _Rig.ready(transport);
        // The scenario's 300 s is also the handshake's: a different value shows that the lifetime is not replaced.
        await rig.writeRefreshed(600000000);
        await rig.expectRefused();
      });

      test('client-unsolicited-control-problem', () async {
        final rig = await _Rig.ready(transport);
        await rig.writeProblem(409, 'stale-credential');
        await rig.expectRefused();
      });

      test('client-refreshed-on-anonymous-session', () async {
        final rig = await _Rig.ready(transport, anonymous: true);
        await rig.writeRefreshed(7200000000);
        await rig.expectRefused();
      });

      test('client-second-refreshed-after-the-answer', () async {
        final rig = await _Rig.ready(transport);
        // Past the 5 s of the server's refresh rate limit, which counts from the handshake.
        rig.harness.time.advance(const Duration(seconds: 150));
        expect(
          await rig.client.refreshAuthentication(),
          const Duration(seconds: 300),
        );
        expect(rig.refreshed, [const Duration(seconds: 300)]);
        await rig.writeRefreshed(600000000);
        await rig.expectRefused(refreshedBefore: 1);
        expect(rig.refreshed, [const Duration(seconds: 300)]);
        expect(rig.client.lifetime, const Duration(seconds: 300));
      });

      test('client-refreshed-after-a-refused-refresh', () async {
        final rig = await _Rig.ready(transport, tokens: ['member', 'refused']);
        await expectLater(
          rig.client.refreshAuthentication(),
          throwsA(isA<AuthenticationRefreshFailed>()),
        );
        expect(rig.failed, hasLength(1));
        expect(rig.client.closeCode, isNull);
        await rig.writeRefreshed(300000000);
        await rig.expectRefused(failedBefore: 1);
      });
    });
  }

  for (final transport in SessionTransportKind.values) {
    test(
      'OT-SES-262 on ${transport.name}: a REFRESH whose write failed is not awaiting an answer (issue 71)',
      () async {
        final rig = await _Rig.ready(transport, failRefreshWrite: true);
        await expectLater(
          rig.client.refreshAuthentication(),
          throwsA(isA<StateError>()),
        );
        expect(rig.client.closeCode, isNull);
        await rig.writeRefreshed(600000000);
        await rig.expectRefused();
      },
    );
  }
}

/// A client past its handshake against the harness server, which also writes the unsolicited frames.
final class _Rig {
  _Rig._(this.harness, this.client);

  final SessionHarness harness;
  final SessionClient client;
  final List<Duration> refreshed = [];
  final List<Problem> failed = [];
  late final Duration _lifetimeBefore;

  static Future<_Rig> ready(
    SessionTransportKind transport, {
    bool anonymous = false,
    bool failRefreshWrite = false,
    List<String> tokens = const ['member', 'member-renewed'],
  }) async {
    final harness = SessionHarness.startReady(
      transport: transport,
      allowAnonymous: anonymous,
    );
    addTearDown(harness.dispose);
    var next = 0;
    final client = SessionClient(
      transport: failRefreshWrite
          ? _RefreshWriteFails(harness.duplex.client)
          : harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: anonymous ? null : (_) async => tokens[next++],
    );
    addTearDown(client.dispose);
    final rig = _Rig._(harness, client);
    client
      ..onAuthenticationRefreshed(rig.refreshed.add)
      ..onAuthenticationRefreshFailed(rig.failed.add);
    await client.handshake();
    rig._lifetimeBefore = client.lifetime!;
    return rig;
  }

  Future<void> writeRefreshed(int expiresInMicroseconds) => _writeFromServer(
    FrameType.refreshed,
    (take) => ProtocolCodec.writeRefreshed(
      harness.duplex.server.codec,
      Refreshed(expiresInMicroseconds),
      take,
    ),
  );

  Future<void> writeProblem(int status, String title) => _writeFromServer(
    FrameType.problem,
    (take) => ProtocolCodec.writeProblem(
      harness.duplex.server.codec,
      ProblemCodes.create(status, title),
      take,
    ),
  );

  Future<void> _writeFromServer(
    FrameType type,
    WireReason Function(void Function(Uint8List bytes) take) write,
  ) => harness.duplex.server.control.write(
    FrameBytes.encodePayload(type, harness.duplex.server.codec, write),
  );

  /// The client closed `protocol-violation` and acted on nothing: its lifetime is the one of the handshake and no
  /// refresh or failed refresh was reported beyond the [refreshedBefore] and [failedBefore] of earlier answers.
  Future<void> expectRefused({
    int refreshedBefore = 0,
    int failedBefore = 0,
  }) async {
    await harness.duplex.client.whenClosed.timeout(const Duration(seconds: 2));
    expect(client.closeCode, SessionCloseCode.protocolViolation);
    expect(client.lifetime, _lifetimeBefore);
    expect(
      refreshed,
      hasLength(refreshedBefore),
      reason: 'no refresh is reported',
    );
    expect(
      failed,
      hasLength(failedBefore),
      reason: 'no failed refresh is reported',
    );
  }
}

/// A [DuplexSession] whose control stream refuses to write a `REFRESH`, as a failing transport does.
final class _RefreshWriteFails implements DuplexSession {
  _RefreshWriteFails(this._inner)
    : control = _RefreshRefusingStream(_inner.control);

  final DuplexSession _inner;

  @override
  final DuplexStream control;

  @override
  SessionTransportKind get transport => _inner.transport;

  @override
  SessionCodecKind get codec => _inner.codec;

  @override
  Future<DuplexStream> openStream() => _inner.openStream();

  @override
  Stream<DuplexStream> acceptStreams() => _inner.acceptStreams();

  @override
  Future<void> sendDatagram(Uint8List payload) => _inner.sendDatagram(payload);

  @override
  Stream<Uint8List> get datagrams => _inner.datagrams;

  @override
  Future<void> close(SessionCloseCode code) => _inner.close(code);

  @override
  SessionCloseCode? get closeCode => _inner.closeCode;

  @override
  Future<void> get whenClosed => _inner.whenClosed;

  @override
  void cancelPending() => _inner.cancelPending();
}

final class _RefreshRefusingStream implements DuplexStream {
  _RefreshRefusingStream(this._inner);

  final DuplexStream _inner;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    if (frame[0] == FrameType.refresh.wire) {
      return Future<void>.error(StateError('the control write failed'));
    }
    return _inner.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<Uint8List?> read() => _inner.read();

  @override
  void cancelRead() => _inner.cancelRead();

  @override
  Future<void> finish() => _inner.finish();

  @override
  Future<void> reset(StreamResetCode code) => _inner.reset(code);

  @override
  StreamResetCode? get peerReset => _inner.peerReset;
}
