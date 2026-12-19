@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  test('a stream with no OPEN is reset timeout at 10 s and gives its cap slot back', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final silent = [
      for (var i = 0; i < SessionLimits.operationStreams; i++)
        await harness.duplex.client.openStream(),
    ];
    await pump();
    final refused = await harness.duplex.client.openStream();
    await harness.waitPeerReset(refused, StreamResetCode.refused);
    harness.time.advance(const Duration(milliseconds: 9999));
    await pump();
    expect(silent.first.peerReset, isNull, reason: 'reset before 10 s');
    harness.time.advance(const Duration(milliseconds: 1));
    for (final stream in silent) {
      await harness.waitPeerReset(stream, StreamResetCode.timeout);
    }
    final stream = await harness.openGet();
    expect((await harness.readStream(stream))?.type, FrameType.message);
  });

  for (final wroteFirst in [false, true]) {
    test(
      'OT-SES-410 a handler that throws${wroteFirst ? ' after a MESSAGE' : ''} ends the call with PROBLEM 500 and no text',
      () async {
        final faults = <Object>[];
        final harness = SessionHarness.startReady(
          handler: _ThrowingHandler(writeFirst: wroteFirst),
          onHostFault: (error, _) => faults.add(error),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openGet();
        if (wroteFirst) {
          expect((await harness.readStream(stream))?.type, FrameType.message);
        }
        final problem = await harness.readStream(stream);
        expect(problem?.type, FrameType.problem);
        final body = harness.readProblem(problem!);
        expect(body.status, 500);
        expect(body.title, 'internal-error');
        expect(body.detail, isNull);
        expect(await harness.readStream(stream), isNull, reason: 'FIN');
        await pump();
        expect(faults, [isA<ArgumentError>()]);
        expect(harness.server.closeCode, isNull);
      },
    );
  }

  test('OT-SES-410 a failing onHostFault does not keep the PROBLEM 500 from the call (issue 36)', () async {
    final uncaught = <Object>[];
    await runZonedGuarded(() async {
      final harness = SessionHarness.startReady(
        handler: _ThrowingHandler(writeFirst: false),
        onHostFault: (error, _) =>
            throw const FormatException('the log failed'),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openGet();
      final problem = await harness.readStream(stream);
      expect(problem?.type, FrameType.problem);
      expect(harness.readProblem(problem!).status, 500);
      expect(await harness.readStream(stream), isNull, reason: 'FIN');
      await pump();
    }, (error, _) => uncaught.add(error));
    expect(uncaught, [isA<FormatException>()], reason: 'raised, not swallowed');
  });

  test('OT-SES-310 unknown operation is 404', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/nope');
    final problem = await harness.readStream(stream);
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 404);
    expect(body.title, 'unknown-operation');
  });

  test('OT-SES-310 push OPEN is 405', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/items/notify');
    final problem = await harness.readStream(stream);
    final body = harness.readProblem(problem!);
    expect(body.status, 405);
    expect(body.title, 'not-allowed');
  });

  test('OT-SES-310 push is 405 before parameters are judged', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/items/notify', [
      const OpenParameter('nope', StringSlotValue('x')),
    ]);
    final body = harness.readProblem((await harness.readStream(stream))!);
    expect(body.status, 405);
    expect(body.title, 'not-allowed');
  });

  test('OT-SES-311 missing parameters is invalid-data', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/items/get/{id}');
    final body = harness.readProblem((await harness.readStream(stream))!);
    expect(body.status, 400);
    expect(body.title, 'invalid-data');
  });

  test('OT-SES-312 forbidden role is 403', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/alerts/raise');
    final body = harness.readProblem((await harness.readStream(stream))!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
  });

  test('empty-roles-denies-all: an authenticated admin is 403 on a deny-all operation', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake(token: 'admin');
    final stream = await harness.openOperation('v1/public/locked');
    final body = harness.readProblem((await harness.readStream(stream))!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    expect(harness.handler.entered.isCompleted, isFalse);
  });

  test('empty-roles-unauthenticated: an anonymous session is 401 on deny-all before OT-SES-312', () async {
    final harness = SessionHarness.startReady(allowAnonymous: true);
    addTearDown(harness.dispose);
    await harness.handshake(token: null);
    final stream = await harness.openOperation('v1/public/locked');
    await harness.writeEnd(stream);
    final body = harness.readProblem((await harness.readStream(stream))!);
    expect(body.status, 401);
    expect(body.title, 'unauthenticated');
    expect(harness.handler.entered.isCompleted, isFalse);
  });

  test(
    'operation-role-override: Audit requires admin, not the hub member role',
    () async {
      final denied = SessionHarness.startReady();
      addTearDown(denied.dispose);
      await denied.handshake();
      final forbidden = await denied.openOperation('v1/items/audit');
      final body = denied.readProblem((await denied.readStream(forbidden))!);
      expect(body.status, 403);
      expect(body.title, 'forbidden');

      final allowed = SessionHarness.startReady();
      addTearDown(allowed.dispose);
      await allowed.handshake(token: 'admin');
      final ok = await allowed.openOperation('v1/items/audit');
      await allowed.writeEnd(ok);
      expect((await allowed.readStream(ok))?.type, FrameType.end);
    },
  );

  test('zero-role-principal-calls-null-roles-operation: outsider calls Welcome with AllowAnonymous false', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake(token: 'outsider');
    final welcome = await harness.openOperation('v1/public/welcome');
    await harness.writeEnd(welcome);
    expect((await harness.readStream(welcome))?.type, FrameType.message);
    expect((await harness.readStream(welcome))?.type, FrameType.end);
    expect(harness.handler.lastPrincipal?.subject, 's3');
  });

  test('OT-SES-221 ready unary returns the item then END', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openGet();
    await harness.writeEnd(stream);
    final message = await harness.readStream(stream);
    expect(message?.type, FrameType.message);
    final end = await harness.readStream(stream);
    expect(end?.type, FrameType.end);
  });

  test('OT-SES-210 JSON codec handshake and call', () async {
    final harness = SessionHarness.startReady(codec: SessionCodecKind.json);
    addTearDown(harness.dispose);
    final authenticated = await harness.handshake();
    expect(
      harness.readAuthenticated(authenticated).expiresInMicroseconds,
      300000000,
    );
    final stream = await harness.openGet();
    await harness.writeEnd(stream);
    final message = await harness.readStream(stream);
    expect(message?.type, FrameType.message);
  });
}

/// A handler that throws, with text that must not reach the wire.
final class _ThrowingHandler implements OperationHandler {
  _ThrowingHandler({required this.writeFirst});

  final bool writeFirst;

  @override
  Future<void> handle(OperationCall operation) async {
    if (writeFirst) {
      await operation.writeMessage(Uint8List.fromList([0xc0]));
    }
    throw ArgumentError('handler secret');
  }
}
