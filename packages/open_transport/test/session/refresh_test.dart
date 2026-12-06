@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  _endedSessionRefreshes();

  test('OT-SES-252 accepted REFRESH answers REFRESHED', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-renewed');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    final body = harness.readRefreshed(refreshed!);
    expect(body.expiresInMicroseconds, 300000000);
    expect(harness.server.principal?.subject, 's1');
  });

  test('OT-SES-252 too soon is 429', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-renewed');
    final first = await harness.readControl();
    expect(first?.type, FrameType.refreshed);
    harness.time.advance(const Duration(seconds: 1));
    await harness.writeRefresh('member-renewed');
    final problem = await harness.readControl();
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 429);
    expect(body.title, 'too-many-calls');
    harness.time.advance(const Duration(seconds: 5));
    await harness.writeRefresh('member-renewed');
    final second = await harness.readControl();
    expect(second?.type, FrameType.refreshed);
  });

  test('OT-SES-252 expired token is 401', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-expired');
    final problem = await harness.readControl();
    final body = harness.readProblem(problem!);
    expect(body.status, 401);
    expect(body.title, 'unauthenticated');
    expect(harness.server.closeCode, isNull);
  });

  test('OT-SES-252 OT-SES-254 other subject closes subject-changed', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('admin');
    final problem = await harness.readControl();
    final body = harness.readProblem(problem!);
    expect(body.status, 403);
    expect(body.title, 'subject-changed');
    await harness.waitClosed(SessionCloseCode.subjectChanged);
  });

  test('OT-SES-252 other issuer is another subject', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    await harness.writeRefresh('member-other-issuer');
    final problem = await harness.readControl();
    final body = harness.readProblem(problem!);
    expect(body.title, 'subject-changed');
    await harness.waitClosed(SessionCloseCode.subjectChanged);
  });

  test(
    'OT-SES-252 stale credential is 409 and the session continues',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(const Duration(seconds: 10));
      await harness.writeRefresh('member-stale');
      final problem = await harness.readControl();
      final body = harness.readProblem(problem!);
      expect(body.status, 409);
      expect(body.title, 'stale-credential');
      final stream = await harness.openGet();
      await harness.writeEnd(stream);
      final message = await harness.readStream(stream);
      expect(message?.type, FrameType.message);
      expect(harness.server.closeCode, isNull);
    },
  );

  test('OT-SES-252 policy refuse is 403 and the session continues', () async {
    final harness = SessionHarness.startReady(policy: RefuseRefreshPolicy());
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 10));
    await harness.writeRefresh('member-renewed');
    final problem = await harness.readControl();
    final body = harness.readProblem(problem!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    expect(harness.server.closeCode, isNull);
  });

  test('OT-SES-252 old iat is forbidden', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 10));
    await harness.writeRefresh('member-old-iat');
    final problem = await harness.readControl();
    final body = harness.readProblem(problem!);
    expect(body.title, 'forbidden');
    expect(harness.server.closeCode, isNull);
  });

  test(
    'OT-SES-256 eleventh REFRESH in sixty seconds closes overloaded',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-renewed');
      final first = await harness.readControl();
      expect(first?.type, FrameType.refreshed);
      for (var i = 0; i < 9; i++) {
        await harness.writeRefresh('member-renewed');
        final problem = await harness.readControl();
        expect(problem?.type, FrameType.problem, reason: 'n=$i');
        expect(harness.readProblem(problem!).title, 'too-many-calls');
      }
      await harness.writeRefresh('member-renewed');
      await harness.waitClosed(SessionCloseCode.overloaded);
    },
  );

  test('OT-SES-258 replayed token is stale', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-replay');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    harness.time.advance(const Duration(seconds: 10));
    await harness.writeRefresh('member-replay');
    final problem = await harness.readControl();
    expect(harness.readProblem(problem!).title, 'stale-credential');
  });

  test('OT-SES-250 REFRESH before ready is protocol-violation', () async {
    final hold = Completer<void>();
    final harness = SessionHarness.create(holdAuthentication: hold.future);
    addTearDown(harness.dispose);
    harness.server.start();
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    await harness.writeRefresh('member-renewed');
    await harness.waitClosed(SessionCloseCode.protocolViolation);
    hold.complete();
  });

  test('OT-SES-253 unary keeps the principal at OPEN', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.handler.holds['v1/items/get/{id}'] = Completer<void>();
    final stream = await harness.openGet();
    await harness.writeEnd(stream);
    await harness.handler.entered.future.timeout(const Duration(seconds: 2));
    final opened = harness.handler.lastPrincipal;
    expect(opened?.subject, 's1');
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-renewed');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    harness.handler.holds['v1/items/get/{id}']!.complete();
    final message = await harness.readStream(stream);
    expect(message?.type, FrameType.message);
    expect(identical(harness.handler.lastPrincipal, opened), isTrue);
  });

  test('OT-SES-253 demote ends a long-lived stream', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.handler.holds['v1/boards/open/{id}'] = Completer<void>();
    final stream = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await harness.handler.entered.future.timeout(const Duration(seconds: 2));
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    final problem = await harness.readStream(stream);
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    harness.handler.holds['v1/boards/open/{id}']!.complete();
  });

  test('OT-SES-253 promote applies to later calls', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final forbidden = await harness.openOperation('v1/alerts/raise');
    final problem = await harness.readStream(forbidden);
    expect(harness.readProblem(problem!).title, 'forbidden');
    harness.time.advance(const Duration(seconds: 60));
    await harness.writeRefresh('member-promoted');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    final allowed = await harness.openOperation('v1/alerts/raise');
    final end = await harness.readStream(allowed);
    expect(end?.type, FrameType.end);
  });

  test('OT-SES-224 OT-SES-225 refresh within grace is accepted', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 303));
    await harness.writeRefresh('member-renewed');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    expect(harness.readRefreshed(refreshed!).expiresInMicroseconds, 300000000);
  });

  test('OT-SES-224 refresh-zero-lifetime is 401', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-zero-lifetime');
    final problem = await harness.readControl();
    expect(harness.readProblem(problem!).status, 401);
    expect(harness.server.closeCode, isNull);
  });

  test('OT-SES-224 refresh-expired-in-tolerance is 401', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-expired-in-tolerance');
    final problem = await harness.readControl();
    expect(harness.readProblem(problem!).title, 'unauthenticated');
    expect(harness.server.closeCode, isNull);
  });
}

void _endedSessionRefreshes() {
  for (final how in ['the client transport closed', 'the server closed']) {
    test(
      'refreshAuthentication after $how throws SessionCancelled (pin)',
      () async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        final client = SessionClient(
          transport: harness.duplex.client,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
            enableAutoRefresh: false,
          ),
          tokens: (_) async => 'member-renewed',
        );
        addTearDown(client.dispose);
        await client.handshake();
        harness.time.advance(const Duration(seconds: 150));
        if (how == 'the server closed') {
          await harness.duplex.server.close(SessionCloseCode.done);
        } else {
          await harness.duplex.client.close(SessionCloseCode.done);
        }
        await expectLater(
          client.refreshAuthentication(),
          throwsA(isA<SessionCancelled>()),
        );
      },
    );
  }
}
