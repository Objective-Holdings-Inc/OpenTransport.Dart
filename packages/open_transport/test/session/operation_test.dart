@TestOn('vm || wasm')
library;

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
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
