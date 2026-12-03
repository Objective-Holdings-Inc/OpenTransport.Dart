@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../../tool/spec_locator.dart';
import 'support/harness.dart';

final UuidValue _stallBoardId = UuidValue.fromString(
  '5f0c8a1e-2b3d-4c5e-8f9a-0b1c2d3e4f50',
);

final UuidValue _laterBoardId = UuidValue.fromString(
  'c3d4e5f6-a7b8-4c9d-8e0f-112233445566',
);

void main() {
  const sessionInSlice = {
    'ready',
    'connect-json-codec',
    'connect-without-protocol',
    'connect-unknown-protocol',
    'connect-answer-not-offered',
    'connect-query-refused',
    'authorization-header-refused',
    'connect-path-case',
    'connect-origin-refused',
    'hello-version-mismatch',
    'hello-minor-differs',
    'hello-malformed-version',
    'first-stream-not-hello',
    'second-hello-stream',
    'authenticate-refused',
    'handshake-timeout',
    'stream-before-ready',
    'second-authenticate',
    'auth-expired',
    'revoked',
    'drain',
    'control-stream-ended',
    'control-stream-unknown-frame',
    'datagram-refused',
    'idle-timeout-below-floor-refused',
    'keep-alive-interval-above-maximum-refused',
  };

  // server-keep-alive sends a QUIC PING (WebTransport) then a WebSocket ping.
  // This slice has no transport binding, so the scenario waits for that package.
  const sessionLaterSlice = {
    'client-close',
    'unidirectional-stream-refused',
    'server-opened-stream-refused',
    'anonymous-session',
    'server-keep-alive',
  };

  const refreshInSlice = {
    'refresh-keeps-session-hot',
    'expiry-without-refresh',
    'refresh-within-grace',
    'refresh-other-subject-closes',
    'refresh-other-issuer-closes',
    'refresh-stale-token',
    'refresh-replayed-token',
    'refresh-expired-token',
    'refresh-policy-refused',
    'refresh-during-unary',
    'refresh-promotes-roles',
    'refresh-too-soon',
    'refresh-flood',
    'refresh-before-ready',
    'token-without-expiry-gets-the-cap',
    'client-schedules-refresh',
    'client-refresh-failed',
    'refresh-old-iat',
    'client-refresh-backoff',
    'client-new-token-after-stale',
    'refresh-expired-in-tolerance',
    'refresh-zero-lifetime',
    'authenticate-expired-in-tolerance',
    'authenticate-zero-lifetime',
    'refresh-demotes-ends-stream',
    'refresh-demote-deadline-expires',
    'refresh-hook-throw-closes',
  };

  const refreshLaterSlice = {
    'refresh-websocket-fallback',
    'refresh-during-record-stream',
    'refresh-demote-unary-finishes',
  };

  test('OT-SES session.json in-slice ids are known', () {
    _assertFile('session.json', sessionInSlice, sessionLaterSlice);
  });

  test('OT-SES refresh.json in-slice ids are known', () {
    _assertFile('refresh.json', refreshInSlice, refreshLaterSlice);
  });

  test('idle-timeout-below-floor-refused', () {
    expect(
      () => SessionHarness.create(
        idleTimeout: const Duration(milliseconds: 29999),
      ),
      throwsA(
        isA<ArgumentError>().having((e) => e.name, 'name', 'idleTimeout'),
      ),
    );
  });

  test('keep-alive-interval-above-maximum-refused', () {
    expect(
      () => SessionHarness.create(
        keepAliveInterval: const Duration(milliseconds: 10001),
      ),
      throwsA(
        isA<ArgumentError>().having((e) => e.name, 'name', 'keepAliveInterval'),
      ),
    );
  });

  test('OT-SES-259 refresh-demote-deadline-expires', () async {
    final handler = _RecordOpenHandler(
      stallOnce: true,
      boardId: _laterBoardId,
      boardTitle: 'Later',
    );
    final harness = SessionHarness.startReady(handler: handler);
    addTearDown(handler.releaseStall);
    addTearDown(harness.dispose);
    await harness.handshake();
    final stalled = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(_stallBoardId)),
    ]);
    await handler.started.future;
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    await _spinUntil(() => harness.time.pendingTimers >= 2);
    harness.time.advance(const Duration(milliseconds: 4999));
    expect(stalled.peerReset, isNull, reason: 'reset before rejudgeDeadline');
    harness.time.advance(const Duration(milliseconds: 1));
    await pump();
    expect(await stalled.read(), isNull);
    expect(stalled.peerReset, StreamResetCode.internalError);
    await harness.writeRefresh('member-renewed');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    handler.resetStarted();
    final live = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(_laterBoardId)),
    ]);
    final message = await harness.readStream(live);
    expect(message?.type, FrameType.message);
    _expectBoard(harness, message!, _laterBoardId, 'Later', 0);
    await handler.started.future;
    harness.time.advance(const Duration(seconds: 5));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    await handler.returned.future.timeout(const Duration(seconds: 2));
    final problem = await harness.readStream(live);
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    expect(body.detail, isNull);
    expect(harness.server.closeCode, isNull, reason: 'session closed');
  });

  test('OT-SES-260 refresh-hook-throw-closes', () async {
    final handler = _RecordOpenHandler(
      boardId: _stallBoardId,
      boardTitle: 'Plan',
    );
    final harness = SessionHarness.startReady(
      onCredentialRefreshed: (_) => throw StateError('hook failed'),
      handler: handler,
    );
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(_stallBoardId)),
    ]);
    final message = await harness.readStream(stream);
    expect(message?.type, FrameType.message);
    _expectBoard(harness, message!, _stallBoardId, 'Plan', 0);
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    await handler.returned.future.timeout(const Duration(seconds: 2));
    final problem = await harness.readStream(stream);
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    expect(body.detail, isNull);
    await harness.waitClosed(SessionCloseCode.internalError);
    expect(harness.duplex.server.closeCode?.reason, 'internal-error');
  });
}

void _assertFile(String file, Set<String> inSlice, Set<String> laterSlice) {
  final root = locateSpec(Directory.current);
  final document = jsonDecode(
    File('${root.path}/conformance/scenarios/$file').readAsStringSync(),
  ) as Map<String, Object?>;
  final ids = <String>{
    for (final scenario in document['scenarios']! as List<Object?>)
      (scenario! as Map<String, Object?>)['id']! as String,
  };
  for (final id in ids) {
    expect(
      inSlice.contains(id) || laterSlice.contains(id),
      isTrue,
      reason: '$file::$id is not classified for this slice',
    );
  }
  for (final id in inSlice) {
    expect(
      ids.contains(id),
      isTrue,
      reason: '$file is missing in-slice id $id',
    );
  }
  for (final id in laterSlice) {
    expect(
      ids.contains(id),
      isTrue,
      reason: '$file is missing later-slice id $id',
    );
  }
}

void _expectBoard(
  SessionHarness harness,
  SessionFrame frame,
  UuidValue id,
  String title,
  int votes,
) {
  Uint8List? expected;
  final reason = ProtocolCodec.writeBoard(
    harness.duplex.client.codec,
    id,
    title,
    votes,
    (bytes) => expected = bytes,
  );
  expect(reason, WireReason.none);
  expect(frame.payload, expected);
}

Future<void> _spinUntil(bool Function() done) async {
  for (var i = 0; i < 30; i++) {
    if (done()) {
      return;
    }
    await pump();
  }
  fail('condition was not met');
}

/// A record-hub stand-in: the first call may stall; later calls write one board
/// `MESSAGE` and return when cancelled.
final class _RecordOpenHandler implements OperationHandler {
  _RecordOpenHandler({
    required this.boardId,
    required this.boardTitle,
    this.stallOnce = false,
  });

  bool stallOnce;
  final UuidValue boardId;
  final String boardTitle;
  Completer<void> started = Completer<void>();
  final Completer<void> returned = Completer<void>();
  final Completer<void> _stallHold = Completer<void>();

  void resetStarted() => started = Completer<void>();

  void releaseStall() {
    if (!_stallHold.isCompleted) {
      _stallHold.complete();
    }
  }

  @override
  Future<void> handle(OperationCall operation) async {
    if (stallOnce) {
      stallOnce = false;
      if (!started.isCompleted) {
        started.complete();
      }
      await _stallHold.future;
      return;
    }
    Uint8List? payload;
    final reason = ProtocolCodec.writeBoard(
      operation.codec,
      boardId,
      boardTitle,
      0,
      (bytes) => payload = bytes,
    );
    expect(reason, WireReason.none);
    await operation.writeMessage(payload!);
    if (!started.isCompleted) {
      started.complete();
    }
    await operation.cancellation;
    if (!returned.isCompleted) {
      returned.complete();
    }
  }
}
