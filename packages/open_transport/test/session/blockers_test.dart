// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/fixture_validator.dart';
import 'support/harness.dart';

void main() {
  test(
    'B1 OT-SES-225 accepted refresh is not closed by the old expiry timer',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(const Duration(seconds: 305), invoke: false);
      await harness.writeRefresh('member-renewed');
      final refreshed = await harness.readControl();
      expect(refreshed?.type, FrameType.refreshed);
      harness.time.invokeQueued();
      await pump();
      expect(harness.server.closeCode, isNull);
      expect(harness.duplex.server.closeCode, isNull);
    },
  );

  test('B2 OT-SES-230 DRAIN and the stream cap are one decision', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.handler.holds['v1/items/watch/{id}'] = Completer<void>();
    final watch = await harness.openOperation('v1/items/watch/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await harness.handler.entered.future.timeout(const Duration(seconds: 2));
    expect(harness.server.liveStreamCount, 1);
    final drain = harness.server.drain();
    final drainFrame = await harness.readControl();
    expect(drainFrame?.type, FrameType.drain);
    final late = await harness.openGet();
    await harness.waitPeerReset(late, StreamResetCode.refused);
    expect(harness.server.liveStreamCount, 1);
    harness.handler.holds['v1/items/watch/{id}']!.complete();
    await harness.readStream(watch);
    await drain.timeout(const Duration(seconds: 2));
    await harness.waitClosed(SessionCloseCode.goingAway);
  });

  test(
    'B3 OT-SES-257 finished calls are dropped from live bookkeeping',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      for (var i = 0; i < 5; i++) {
        final stream = await harness.openGet();
        await harness.writeEnd(stream);
        expect((await harness.readStream(stream))?.type, FrameType.message);
        expect((await harness.readStream(stream))?.type, FrameType.end);
      }
      await pump();
      expect(harness.server.liveStreamCount, 0);
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-renewed');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      expect(harness.server.liveStreamCount, 0);
    },
  );

  test(
    'B4 OT-SES-253 re-judge does not write a stream the handler still owns',
    () async {
      final writing = WritingHandler();
      final harness = SessionHarness.startReady(handler: writing);
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/boards/open/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await writing.started.future.timeout(const Duration(seconds: 2));
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-demoted');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      SessionFrame? problem;
      while (true) {
        final frame = await harness.readStream(stream);
        if (frame == null) {
          break;
        }
        if (frame.type == FrameType.problem) {
          problem = frame;
          break;
        }
      }
      expect(problem?.type, FrameType.problem);
      expect(harness.readProblem(problem!).title, 'forbidden');
      final after = await harness.readStream(stream);
      expect(after?.type, isNot(FrameType.message));
      await pump();
      expect(writing.writesAfterCancel, 0);
    },
  );

  test(
    'B5 OT-SES-201 control-stream end during handshake is protocol-violation',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.writeHello();
      await harness.readControl();
      await harness.duplex.client.control.finish();
      await harness.waitClosed(SessionCloseCode.protocolViolation);
      expect(
        harness.server.closeCode,
        isNot(SessionCloseCode.handshakeTimeout),
      );
    },
  );

  test('dispose of a blocked handshake does not hang', () async {
    final harness = SessionHarness.create();
    harness.server.start();
    await harness.server.dispose().timeout(const Duration(seconds: 2));
  });

  test(
    'N1 validator throw closes internal-error without the exception text',
    () async {
      final harness = SessionHarness.startReady(validator: ThrowingValidator());
      addTearDown(harness.dispose);
      await harness.writeHello();
      await harness.writeAuthenticate('member');
      await harness.readControl();
      // OT-SES-227: the code name only, and no PROBLEM before the close.
      await harness.waitClosed(SessionCloseCode.internalError);
      expect(harness.duplex.server.closeCode?.reason, 'internal-error');
      expect(await harness.readControl(), isNull);
    },
  );

  test(
    'N1 hanging refresh validator closes internal-error at the deadline',
    () async {
      final harness = SessionHarness.startReady(
        validator: _HangAfterHandshake(),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-renewed');
      await pump();
      harness.time.advance(const Duration(seconds: 10));
      await harness.waitClosed(SessionCloseCode.internalError);
    },
  );

  test('N3 duplicate forced token is not written', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (_) async => 'member',
    );
    addTearDown(client.dispose);
    await client.handshake();
    await expectLater(
      client.refreshAuthentication(),
      throwsA(isA<AuthenticationRefreshFailed>()),
    );
    expect(client.closeCode, isNull);
    expect(harness.server.closeCode, isNull);
  });

  test(
    'OT-SES-261 a refresh ended by internal-error changes nothing',
    () async {
      final duplex = MemoryDuplexPair();
      var counter = 0;
      final client = SessionClient(
        transport: duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'token-${counter++}',
      );
      addTearDown(client.dispose);
      final refreshed = <Duration>[];
      final failed = <Problem>[];
      client
        ..onAuthenticationRefreshed(refreshed.add)
        ..onAuthenticationRefreshFailed(failed.add);
      unawaited(client.handshake());
      await duplex.server.control.read();
      await duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.hello,
          duplex.server.codec,
          (take) => ProtocolCodec.writeHello(
            duplex.server.codec,
            const Hello('2.1'),
            take,
          ),
        ),
      );
      await duplex.server.control.read();
      await duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.authenticated,
          duplex.server.codec,
          (take) => ProtocolCodec.writeAuthenticated(
            duplex.server.codec,
            const Authenticated(300000000),
            take,
          ),
        ),
      );
      await pump();
      const lifetime = Duration(seconds: 300);
      expect(client.lifetime, lifetime);
      Object? refreshError;
      unawaited(
        client.refreshAuthentication().then<void>(
          (_) {},
          onError: (Object error) => refreshError = error,
        ),
      );
      final raw = await duplex.server.control.read();
      final refresh = FrameCodec.tryRead(
        raw!,
        duplex.server.transport,
        SessionLimits.messagePayload,
      );
      expect(refresh.frame?.type, FrameType.refresh);
      await duplex.server.close(SessionCloseCode.internalError);
      for (var i = 0; i < 30 && refreshError == null; i++) {
        await pump();
      }
      expect(refreshError, isA<SessionCancelled>());
      // OT-SES-261 acceptance 3: the close carries the code name only, no server text.
      expect(client.closeCode, SessionCloseCode.internalError);
      expect(client.closeCode?.reason, 'internal-error');
      expect(client.lifetime, lifetime);
      expect(refreshed, isEmpty);
      expect(failed, isEmpty);
      // A refresh started after the session ended is the same error, not a transport error.
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
    },
  );

  test('N6 huge expiresIn closes protocol-violation', () async {
    final duplex = MemoryDuplexPair();
    final client = SessionClient(
      transport: duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        enableAutoRefresh: false,
      ),
      tokens: (_) async => 'member',
    );
    addTearDown(client.dispose);
    unawaited(client.handshake());
    final hello = await duplex.server.control.read();
    expect(hello, isNotNull);
    await duplex.server.control.write(
      FrameBytes.encodePayload(
        FrameType.hello,
        duplex.server.codec,
        (take) => ProtocolCodec.writeHello(
          duplex.server.codec,
          const Hello('2.1'),
          take,
        ),
      ),
    );
    await duplex.server.control.read();
    await duplex.server.control.write(
      FrameBytes.encodePayload(
        FrameType.authenticated,
        duplex.server.codec,
        (take) => ProtocolCodec.writeAuthenticated(
          duplex.server.codec,
          const Authenticated(RefreshSchedule.maxMicroseconds + 1),
          take,
        ),
      ),
    );
    await duplex.client.whenClosed.timeout(const Duration(seconds: 2));
    expect(client.closeCode, SessionCloseCode.protocolViolation);
  });

  test(
    'N6 PROBLEM status outside the closed list is protocol-violation',
    () async {
      final duplex = MemoryDuplexPair();
      var counter = 0;
      final client = SessionClient(
        transport: duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'token-${counter++}',
      );
      addTearDown(client.dispose);
      final failed = <Problem>[];
      client.onAuthenticationRefreshFailed(failed.add);
      unawaited(client.handshake());
      await duplex.server.control.read();
      await duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.hello,
          duplex.server.codec,
          (take) => ProtocolCodec.writeHello(
            duplex.server.codec,
            const Hello('2.1'),
            take,
          ),
        ),
      );
      await duplex.server.control.read();
      await duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.authenticated,
          duplex.server.codec,
          (take) => ProtocolCodec.writeAuthenticated(
            duplex.server.codec,
            const Authenticated(300000000),
            take,
          ),
        ),
      );
      await pump();
      // The PROBLEM answers a REFRESH, so only its status can refuse it (a PROBLEM that answers none is OT-SES-262).
      final refresh = client.refreshAuthentication();
      expect(
        FrameCodec.tryRead(
          (await duplex.server.control.read())!,
          duplex.server.transport,
          SessionLimits.messagePayload,
        ).frame?.type,
        FrameType.refresh,
      );
      await duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.problem,
          duplex.server.codec,
          (take) => ProtocolCodec.writeProblem(
            duplex.server.codec,
            ProblemCodes.create(418, 'teapot'),
            take,
          ),
        ),
      );
      await duplex.client.whenClosed.timeout(const Duration(seconds: 2));
      expect(client.closeCode, SessionCloseCode.protocolViolation);
      expect(failed, isEmpty);
      await expectLater(refresh, throwsA(isA<SessionCancelled>()));
    },
  );

  test('OT-SES-253 demote releases a write blocked on a full stream and writes PROBLEM once', () async {
    final handler = _QueueBlockHandler();
    final harness = SessionHarness.startReady(handler: handler);
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await handler.blocked.future;
    await pump();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    await _spinUntil(() => handler.writeReleased);
    var problems = 0;
    var messagesAfter = 0;
    var seenProblem = false;
    while (true) {
      final frame = await harness.readStream(stream);
      if (frame == null) {
        break;
      }
      if (frame.type == FrameType.problem) {
        problems++;
        seenProblem = true;
        expect(harness.readProblem(frame).status, 403);
        expect(harness.readProblem(frame).title, 'forbidden');
        expect(harness.readProblem(frame).detail, isNull);
      } else if (seenProblem) {
        messagesAfter++;
      }
    }
    expect(problems, 1);
    expect(messagesAfter, 0);
    // The client had not ended its direction: the PROBLEM is followed by a reset with cancel (OT-SES-332).
    expect(stream.peerReset, StreamResetCode.cancel);
    expect(harness.server.closeCode, isNull);
  });

  test(
    'OT-SES-253 dispose returns while a demote is blocked on a full stream',
    () async {
      final handler = _QueueBlockHandler();
      final harness = SessionHarness.startReady(handler: handler);
      await harness.handshake();
      await harness.openOperation('v1/boards/open/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.blocked.future;
      await pump();
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-demoted');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      await harness.server.dispose().timeout(const Duration(seconds: 2));
      expect(handler.writeReleased, isTrue);
    },
  );

  test('OT-SES-253 a handler that ignores cancel is reset internal-error at the rejudge deadline', () async {
    final handler = _IgnoreCancelHandler();
    final harness = SessionHarness.startReady(handler: handler);
    addTearDown(() {
      if (!handler.release.isCompleted) {
        handler.release.complete();
      }
    });
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await handler.started.future;
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    await _spinUntil(() => harness.time.pendingTimers >= 2);
    harness.time.advance(
      const Duration(seconds: SessionLimits.rejudgeDeadlineSeconds),
    );
    expect(await stream.read(), isNull);
    expect(stream.peerReset, StreamResetCode.internalError);
    await harness.writeRefresh('member-renewed');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    expect(harness.server.closeCode, isNull);
  });

  test('OT-SES-259 demote bounds a PROBLEM the peer never reads', () async {
    final handler = _UnreadFilledHandler();
    final harness = SessionHarness.startReady(handler: handler);
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await handler.filled.future.timeout(const Duration(seconds: 2));
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    await _spinUntil(() => harness.time.pendingTimers >= 2);
    harness.time.advance(
      const Duration(seconds: SessionLimits.rejudgeDeadlineSeconds),
    );
    await pump();
    expect(stream.peerReset, StreamResetCode.internalError);
    var problems = 0;
    while (true) {
      final frame = await harness.readStream(stream);
      if (frame == null) {
        break;
      }
      if (frame.type == FrameType.problem) {
        problems++;
      }
    }
    expect(problems, 0);
    await harness.writeRefresh('member-renewed');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    expect(harness.server.closeCode, isNull);
    await harness.server.dispose().timeout(const Duration(seconds: 2));
  });

  test('OT-SES-252 the five-second gap is from the accept and is judged before validation', () async {
    final validator = _HoldValidator();
    final harness = SessionHarness.startReady(validator: validator);
    addTearDown(harness.dispose);
    await harness.handshake();
    final baseline = validator.calls;
    harness.time.advance(const Duration(seconds: 150));
    validator.hold = true;
    await harness.writeRefresh('member-renewed');
    await validator.entered.future;
    await harness.writeRefresh('member-renewed');
    harness.time.advance(const Duration(seconds: 6));
    validator.release();
    expect((await harness.readControl())?.type, FrameType.refreshed);
    final refused = await harness.readControl();
    expect(refused?.type, FrameType.problem);
    final body = harness.readProblem(refused!);
    expect(body.status, 429);
    expect(body.title, 'too-many-calls');
    expect(
      validator.calls,
      baseline + 1,
      reason: 'a too-soon REFRESH is refused before validation',
    );
    harness.time.advance(
      const Duration(seconds: SessionLimits.refreshMinIntervalSeconds),
    );
    await harness.writeRefresh('member-renewed');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    expect(validator.calls, baseline + 2);
    expect(harness.server.closeCode, isNull);
  });

  test('OT-SES-253 a throwing onCredentialRefreshed still re-judges then closes internal-error', () async {
    final harness = SessionHarness.startReady(
      onCredentialRefreshed: (_) => throw StateError('hook failed'),
    );
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.handler.holds['v1/boards/open/{id}'] = Completer<void>();
    final stream = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await harness.handler.entered.future;
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    final problem = await harness.readStream(stream);
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    expect(body.detail, isNull);
    await harness.waitClosed(SessionCloseCode.internalError);
    expect(harness.duplex.server.closeCode?.reason, 'internal-error');
    await harness.dispose();
  });

  test('N7 peer close code is visible on the other session', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    await harness.server.revoke();
    await harness.duplex.client.whenClosed.timeout(const Duration(seconds: 2));
    expect(harness.duplex.client.closeCode, SessionCloseCode.authExpired);
  });

  test('N6 roles are copied so later mutation cannot change the gate', () {
    final roles = ['member'];
    final principal = SessionPrincipal(
      subject: 's1',
      issuer: 'https://issuer.example',
      roles: roles,
    );
    roles.add('admin');
    expect(principal.holdsAny(const ['admin']), isFalse);
    expect(principal.holdsAny(const ['member']), isTrue);
  });
}

/// Spins the event queue. A condition that never arrives fails without a sleep.
Future<void> _spinUntil(bool Function() done) async {
  for (var i = 0; i < 30; i++) {
    if (done()) {
      return;
    }
    await pump();
  }
  fail('condition was not met');
}

/// Fills the in-memory stream until the next write waits, and records when that wait ends.
final class _QueueBlockHandler implements OperationHandler {
  final Completer<void> blocked = Completer<void>();
  bool writeReleased = false;

  @override
  Future<void> handle(OperationCall operation) async {
    var issued = 0;
    while (!operation.isCancelled) {
      Uint8List? payload;
      ProtocolCodec.writeTick(
        operation.codec,
        issued,
        (bytes) => payload = bytes,
      );
      issued++;
      final write = operation.writeMessage(payload!);
      if (issued == MemoryDuplexPair.streamFrameCapacity + 1 &&
          !blocked.isCompleted) {
        blocked.complete();
      }
      try {
        await write;
      } on SessionCancelled {
        writeReleased = true;
        return;
      }
      if (operation.isCancelled) {
        writeReleased = true;
        return;
      }
    }
  }
}

/// Fills the data slots and the extra terminal slot, then waits to be cancelled.
///
/// The peer never reads. The re-judge `PROBLEM` write then waits in `add`.
final class _UnreadFilledHandler implements OperationHandler {
  final Completer<void> filled = Completer<void>();

  @override
  Future<void> handle(OperationCall operation) async {
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      Uint8List? payload;
      ProtocolCodec.writeTick(operation.codec, i, (bytes) => payload = bytes);
      await operation.writeMessage(payload!);
    }
    Uint8List? extra;
    ProtocolCodec.writeTick(
      operation.codec,
      MemoryDuplexPair.streamFrameCapacity,
      (bytes) => extra = bytes,
    );
    await operation.stream.write(
      FrameBytes.encode(SessionFrame(FrameType.message, extra!)),
      terminal: true,
    );
    if (!filled.isCompleted) {
      filled.complete();
    }
    await operation.cancellation;
  }
}

/// Holds the handler open and does not observe cancellation.
final class _IgnoreCancelHandler implements OperationHandler {
  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();

  @override
  Future<void> handle(OperationCall operation) async {
    if (!started.isCompleted) {
      started.complete();
    }
    await release.future;
  }
}

/// Holds the first [validate] after [hold] is set, and counts every call.
final class _HoldValidator implements CredentialValidator {
  final FixtureValidator _inner = FixtureValidator();
  final Completer<void> entered = Completer<void>();
  final Completer<void> _gate = Completer<void>();
  bool hold = false;
  int calls = 0;

  void release() {
    if (!_gate.isCompleted) {
      _gate.complete();
    }
  }

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    calls++;
    if (hold) {
      if (!entered.isCompleted) {
        entered.complete();
      }
      await _gate.future;
    }
    return _inner.validate(token, now);
  }
}

final class _HangAfterHandshake implements CredentialValidator {
  final FixtureValidator _inner = FixtureValidator();
  bool _ready = false;

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    if (!_ready) {
      _ready = true;
      return _inner.validate(token, now);
    }
    return Completer<CredentialValidation>().future;
  }
}
