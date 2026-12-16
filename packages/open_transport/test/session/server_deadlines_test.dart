// OT-SES-944: the terminal frame that a handler writes is bounded by `terminalWriteDeadline`; OT-SES-111 and OT-SES-224: the
// `expiresIn` that a server sends never passes the maximum credential lifetime, whatever the wall clock does between the moment the
// expiry was computed and the moment the frame is sent.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/desk_catalog.dart';
import 'support/fake_clock.dart';
import 'support/fixture_validator.dart';
import 'support/forwarding_session.dart';
import 'support/harness.dart';
import 'support/holding_session.dart';

Future<void> _settle() async {
  for (var i = 0; i < 8; i++) {
    await pump();
  }
}

/// A handler that fills the queue of its stream (the client reads nothing) and then writes `END`, which the transport cannot take.
final class _EndBehindAFullQueue implements OperationHandler {
  final Completer<void> endWritten = Completer<void>();
  bool abandoned = false;
  bool laterWriteRefused = false;

  @override
  Future<void> handle(OperationCall call) async {
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      Uint8List? payload;
      ProtocolCodec.writeTick(call.codec, i, (bytes) => payload = bytes);
      await call.writeMessage(payload!);
    }
    endWritten.complete();
    try {
      await call.writeEnd();
    } on SessionCancelled {
      abandoned = true;
    }
    // The call ended with the reset: nothing more is written on the stream, and the handler is told so.
    try {
      await call.writeProblem(ProblemCodes.internalError);
    } on SessionCancelled {
      laterWriteRefused = true;
    }
  }
}

void main() {
  group('OT-SES-944 the terminal frame of a handler is bounded by terminalWriteDeadline', () {
    Future<(SessionHarness, DuplexStream, _EndBehindAFullQueue)> serve(
      Duration? deadline,
    ) async {
      final handler = _EndBehindAFullQueue();
      final harness = SessionHarness.startReady(
        handler: handler,
        terminalWriteDeadline: deadline,
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/items/watch/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.endWritten.future.timeout(const Duration(seconds: 2));
      await _settle();
      return (harness, stream, handler);
    }

    test('a deadline of one second resets the stream internal-error at one second, and not before', () async {
      final (harness, stream, handler) = await serve(
        const Duration(seconds: 1),
      );
      harness.time.advance(const Duration(milliseconds: 999));
      await _settle();
      expect(stream.peerReset, isNull, reason: 'not at 999 ms');
      expect(handler.abandoned, isFalse);
      harness.time.advance(const Duration(milliseconds: 1));
      await _settle();
      expect(stream.peerReset, StreamResetCode.internalError);
      expect(
        handler.abandoned,
        isTrue,
        reason: 'the write of END was abandoned',
      );
      expect(
        handler.laterWriteRefused,
        isTrue,
        reason: 'the call is over: no further frame is written',
      );
      expect(harness.server.closeCode, isNull, reason: 'the session goes on');
    });

    test('the default deadline is five seconds: nothing at 4,999 ms, the reset at 5,000 ms', () async {
      final (harness, stream, handler) = await serve(null);
      harness.time.advance(const Duration(milliseconds: 4999));
      await _settle();
      expect(stream.peerReset, isNull);
      harness.time.advance(const Duration(milliseconds: 1));
      await _settle();
      expect(stream.peerReset, StreamResetCode.internalError);
      expect(handler.abandoned, isTrue);
    });

    test('terminal-write-deadline-at-30-seconds-accepted: the ceiling is a deadline that works', () async {
      final (harness, stream, _) = await serve(const Duration(seconds: 30));
      harness.time.advance(const Duration(milliseconds: 29999));
      await _settle();
      expect(stream.peerReset, isNull);
      harness.time.advance(const Duration(milliseconds: 1));
      await _settle();
      expect(stream.peerReset, StreamResetCode.internalError);
    });

    test('a terminal frame that the transport takes is not reset: a call whose client reads is answered whatever the deadline', () async {
      final harness = SessionHarness.startReady(
        terminalWriteDeadline: const Duration(seconds: 1),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openGet();
      expect((await harness.readStream(stream))?.type, FrameType.message);
      expect((await harness.readStream(stream))?.type, FrameType.end);
      harness.time.advance(const Duration(seconds: 2));
      await _settle();
      expect(stream.peerReset, isNull);
    });

    test('terminalWriteDeadline shorter than rejudgeDeadline does not cut off OT-SES-259 PROBLEM 403', () async {
      final handler = _FullWithTerminalSlotHandler();
      final harness = SessionHarness.startReady(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        rejudgeDeadline: const Duration(seconds: 5),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/boards/open/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.filled.future.timeout(const Duration(seconds: 2));
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-demoted');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      await _settle();
      harness.time.advance(const Duration(seconds: 1));
      await _settle();
      expect(
        stream.peerReset,
        isNull,
        reason: 'rejudgeDeadline is 5 s, not terminalWriteDeadline 1 s',
      );
      harness.time.advance(const Duration(seconds: 1));
      await _settle();
      expect(stream.peerReset, isNull, reason: 'still inside 5 s at 2 s');
      Problem? problem;
      for (var i = 0; i <= MemoryDuplexPair.streamFrameCapacity + 2; i++) {
        final frame = await harness.readStream(stream);
        if (frame == null) {
          break;
        }
        if (frame.type == FrameType.problem) {
          problem = harness.readProblem(frame);
          break;
        }
      }
      expect(problem, isNotNull);
      expect(problem!.status, 403);
      expect(problem.title, 'forbidden');
    });

    test('equal terminalWriteDeadline and rejudgeDeadline reset internal-error only once', () async {
      final handler = _FullWithTerminalSlotHandler();
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        rejudgeDeadline: const Duration(seconds: 1),
        wrapServer: (inner) => recording = _RecordingSession(inner),
      );
      harness.server.start();
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/boards/open/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.filled.future.timeout(const Duration(seconds: 2));
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-demoted');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      await _settle();
      harness.time.advance(const Duration(seconds: 1));
      await _settle();
      expect(stream.peerReset, StreamResetCode.internalError);
      expect(
        recording.resets.where((c) => c == StreamResetCode.internalError),
        hasLength(1),
      );
    });

    for (final useProblem in [false, true]) {
      test(
        'blocked writeMessage holding the write mutex lets concurrent ${useProblem ? 'writeProblem' : 'writeEnd'} reset at terminalWriteDeadline and release the slot without double-decrement',
        () async {
          final handler = _BlockedWriteAndTerminalHandler(
            useProblem: useProblem,
          );
          late _RecordingSession recording;
          final harness = SessionHarness.create(
            handler: handler,
            terminalWriteDeadline: const Duration(seconds: 1),
            wrapServer: (inner) => recording = _RecordingSession(inner),
          );
          harness.server.start();
          addTearDown(() {
            if (!handler.releaseFirst.isCompleted) {
              handler.releaseFirst.complete();
            }
            if (!handler.releaseOthers.isCompleted) {
              handler.releaseOthers.complete();
            }
            recording.releaseReset();
          });
          addTearDown(harness.dispose);
          await harness.handshake();
          final first = await harness.openOperation('v1/items/watch/{id}', [
            OpenParameter('id', UuidSlotValue(itemId)),
          ]);
          await handler.queued.future.timeout(const Duration(seconds: 2));
          await _settle();
          // Fill the remaining 97 slots of OT-SES-951.
          for (var i = 1; i < SessionLimits.operationStreams; i++) {
            await harness.openOperation('v1/items/watch/{id}', [
              OpenParameter('id', UuidSlotValue(itemId)),
            ]);
          }
          await _settle();
          final rejected = await harness.openOperation('v1/items/watch/{id}', [
            OpenParameter('id', UuidSlotValue(itemId)),
          ]);
          await _settle();
          expect(rejected.peerReset, StreamResetCode.refused);

          harness.time.advance(const Duration(milliseconds: 999));
          await _settle();
          expect(first.peerReset, isNull);

          harness.time.advance(const Duration(milliseconds: 1));
          await _settle();
          expect(first.peerReset, StreamResetCode.internalError);
          expect(handler.terminalCancelled, isTrue);
          expect(handler.messageCancelled, isTrue);
          expect(handler.laterStreamWriteRefused, isTrue);
          expect(handler.laterFinishRefused, isTrue);

          // Even before the stuck handler returns, the slot is free.
          final replacement = await harness.openOperation(
            'v1/items/watch/{id}',
            [OpenParameter('id', UuidSlotValue(itemId))],
          );
          await _settle();
          expect(replacement.peerReset, isNull);

          // Releasing only the first handler must not double-decrement _openOperations (98 remain open).
          handler.releaseFirst.complete();
          await _settle();
          expect(
            harness.server.liveStreamCount,
            SessionLimits.operationStreams,
          );
          final stillRejected = await harness.openOperation(
            'v1/items/watch/{id}',
            [OpenParameter('id', UuidSlotValue(itemId))],
          );
          await _settle();
          expect(stillRejected.peerReset, StreamResetCode.refused);
        },
      );
    }

    test('blocked writeMessage holding the write mutex completes drain immediately at terminalWriteDeadline and rejects writes while reset is in flight', () async {
      final handler = _BlockedWriteAndTerminalHandler(useProblem: false);
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        wrapServer: (inner) =>
            recording = _RecordingSession(inner, holdReset: true),
      );
      harness.server.start();
      addTearDown(() {
        if (!handler.releaseFirst.isCompleted) {
          handler.releaseFirst.complete();
        }
        if (!handler.releaseOthers.isCompleted) {
          handler.releaseOthers.complete();
        }
        recording.releaseReset();
      });
      addTearDown(harness.dispose);
      await harness.handshake();
      await harness.openOperation('v1/items/watch/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.queued.future.timeout(const Duration(seconds: 2));
      await _settle();

      var drained = false;
      final drain = harness.server.drain().then((_) => drained = true);
      expect((await harness.readControl())?.type, FrameType.drain);
      await _settle();
      expect(drained, isFalse);

      harness.time.advance(const Duration(seconds: 1));
      await recording.resetEntered.future.timeout(const Duration(seconds: 2));
      // While _inner.reset is still awaiting, _abandoned is already set synchronously.
      await expectLater(
        handler.call.stream.write(
          FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(0))),
        ),
        throwsA(isA<SessionCancelled>()),
      );
      await expectLater(
        handler.call.stream.finish(),
        throwsA(isA<SessionCancelled>()),
      );

      recording.releaseReset();
      await _settle();
      await drain.timeout(const Duration(seconds: 2));
      expect(drained, isTrue);
    });

    test('blocked _writeChannel holding the write mutex lets concurrent writeEnd reset and immediately free the channel and box', () async {
      final handler = _ChannelTriggerEndHandler();
      final harness = SessionHarness.startReady(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
      );
      addTearDown(() {
        if (!handler.release.isCompleted) {
          handler.release.complete();
        }
      });
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/items/client');
      await harness.writeEnd(stream);
      await handler.entered.future.timeout(const Duration(seconds: 2));
      await _settle();
      Uint8List tick(int value) {
        late Uint8List encoded;
        ProtocolCodec.writeTick(
          harness.duplex.client.codec,
          value,
          (bytes) => encoded = bytes,
        );
        return encoded;
      }

      for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity + 4; i++) {
        expect(
          await harness.server.push('v1/items/notify', (codec, take) {
            take(tick(i));
            return WireReason.none;
          }),
          ClientPushResult.queued,
        );
      }
      await _settle();
      handler.triggerEnd();
      await _settle();
      harness.time.advance(const Duration(seconds: 1));
      await _settle();
      expect(stream.peerReset, StreamResetCode.internalError);
      expect(handler.call.isCancelled, isTrue);
      expect(handler.endCancelled, isTrue);
      expect(harness.server.liveStreamCount, 0);
      expect(
        await harness.server.push('v1/items/notify', (codec, take) {
          take(tick(999));
          return WireReason.none;
        }),
        ClientPushResult.closed,
      );
      // Reopening immediately succeeds without 409 client-already-open even before handler returns.
      final again = await harness.openOperation('v1/items/client');
      await harness.writeEnd(again);
      await _settle();
      expect(again.peerReset, isNull);
      expect(harness.server.liveStreamCount, 1);
    });

    for (final terminal in [false, true]) {
      test(
        'a failing caller-supplied abandon future (terminal: $terminal) does not leak unhandled zone errors or reset internal-error',
        () async {
          final unhandled = <Object>[];
          await runZonedGuarded(() async {
            final handler = _FailingAbandonHandler(terminal: terminal);
            final harness = SessionHarness.startReady(
              handler: handler,
              terminalWriteDeadline: const Duration(seconds: 1),
            );
            try {
              await harness.handshake();
              final stream = await harness.openOperation(
                'v1/items/watch/{id}',
                [OpenParameter('id', UuidSlotValue(itemId))],
              );
              await handler.waiting.future.timeout(const Duration(seconds: 2));
              await _settle();
              handler.fail();
              await handler.done.future.timeout(const Duration(seconds: 2));
              await _settle();
              expect(handler.caught, isA<StateError>());
              expect(stream.peerReset, isNull);
              harness.time.advance(const Duration(seconds: 2));
              await _settle();
              expect(stream.peerReset, isNull);
              expect(
                harness.time.pendingTimers,
                1,
                reason: 'only expiry timer remains',
              );
            } finally {
              await harness.dispose();
            }
          }, (error, _) => unhandled.add(error));
          expect(unhandled, isEmpty);
        },
      );
    }

    for (final useDispose in [false, true]) {
      test(
        '${useDispose ? 'disposing' : 'closing'} a session while writeEnd is stalled cancels timers and skips internal-error reset (OT-SES-241)',
        () async {
          final (harness, stream, _) = await serve(const Duration(seconds: 1));
          if (useDispose) {
            await harness.dispose();
          } else {
            await harness.server.revoke();
          }
          await _settle();
          expect(harness.time.pendingTimers, 0);
          expect(stream.peerReset, isNull);
          harness.time.advance(const Duration(seconds: 5));
          await _settle();
          expect(stream.peerReset, isNull);
        },
      );

      test(
        '${useDispose ? 'disposing' : 'closing'} a session while _writeStreamProblem is stalled cancels timers and skips internal-error reset (OT-SES-241)',
        () async {
          late _RecordingSession recording;
          final harness = SessionHarness.create(
            terminalWriteDeadline: const Duration(seconds: 1),
            wrapServer: (inner) => recording = _RecordingSession(
              inner,
              holdFrame: FrameType.problem,
            ),
          );
          harness.server.start();
          addTearDown(() async {
            recording.releaseWrite();
            await harness.dispose();
          });
          await harness.handshake();
          final stream = await harness.openOperation('v1/no/such/operation');
          await recording.writeEntered.future.timeout(
            const Duration(seconds: 2),
          );
          await _settle();
          if (useDispose) {
            await harness.dispose();
          } else {
            await harness.server.revoke();
          }
          await _settle();
          expect(harness.time.pendingTimers, 0);
          expect(stream.peerReset, isNull);
          expect(recording.resets, isEmpty);
          harness.time.advance(const Duration(seconds: 5));
          await _settle();
          expect(stream.peerReset, isNull);
          expect(recording.resets, isEmpty);
        },
      );
    }

    test('_writeStreamProblem resets internal-error at terminalWriteDeadline when the peer never takes PROBLEM', () async {
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        terminalWriteDeadline: const Duration(seconds: 1),
        wrapServer: (inner) =>
            recording = _RecordingSession(inner, holdFrame: FrameType.problem),
      );
      harness.server.start();
      addTearDown(() async {
        recording.releaseWrite();
        await harness.dispose();
      });
      await harness.handshake();
      final stream = await harness.openOperation('v1/no/such/operation');
      await recording.writeEntered.future.timeout(const Duration(seconds: 2));
      await _settle();
      harness.time.advance(const Duration(milliseconds: 999));
      await _settle();
      expect(stream.peerReset, isNull);
      harness.time.advance(const Duration(milliseconds: 1));
      await _settle();
      expect(stream.peerReset, StreamResetCode.internalError);
    });

    test('client channel deadlineLeft is clamped to terminalWriteDeadline when the wall clock rewinds', () async {
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        withoutHandler: true,
        terminalWriteDeadline: const Duration(seconds: 5),
        wrapServer: (inner) =>
            recording = _RecordingSession(inner, holdFrame: FrameType.problem),
      );
      harness.server.start();
      addTearDown(() async {
        recording.releaseWrite();
        await harness.dispose();
      });
      await harness.handshake();
      final stream = await harness.openOperation('v1/items/client');
      await harness.writeEnd(stream);
      await _settle();
      Uint8List tick(int value) {
        late Uint8List encoded;
        ProtocolCodec.writeTick(
          harness.duplex.client.codec,
          value,
          (bytes) => encoded = bytes,
        );
        return encoded;
      }

      var pushed = 0;
      for (var i = 0; i <= SessionLimits.clientChannelQueueCalls + 64; i++) {
        final result = await harness.server.push('v1/items/notify', (
          codec,
          take,
        ) {
          take(tick(i));
          return WireReason.none;
        });
        if (result == ClientPushResult.closed) {
          break;
        }
        pushed++;
      }
      // Rewind the wall clock by 10 s after the channel deadline was armed.
      harness.time.advance(const Duration(seconds: -10));
      // Drain all queued PUSH frames so _writeChannel reaches PROBLEM 503 client-too-slow.
      for (var i = 0; i < pushed; i++) {
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.push);
      }
      await recording.writeEntered.future.timeout(const Duration(seconds: 2));
      await _settle();
      harness.time.advance(const Duration(milliseconds: 4999));
      await _settle();
      expect(stream.peerReset, isNull);
      harness.time.advance(const Duration(milliseconds: 1));
      await _settle();
      expect(
        stream.peerReset,
        StreamResetCode.internalError,
        reason: 'clamped to 5 s, not stretched to 15 s by the 10 s rewind',
      );
    });
  });

  group('OT-SES-111 the expiresIn of a server never passes the maximum credential lifetime', () {
    test('the same for REFRESHED: a clock that steps back while the refresh is validated does not make REFRESHED carry more than 24 hours', () async {
      final validator = _SlowNoExpiryOnRefresh();
      final harness = SessionHarness.startReady(
        validator: validator,
        maximumCredentialLifetime: const Duration(hours: 24),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(const Duration(seconds: 150));
      await harness.writeRefresh('member-renewed-no-expiry');
      await validator.started.future;
      harness.time.advance(const Duration(seconds: -5));
      validator.release();
      final refreshed = await harness.readControl();
      expect(refreshed?.type, FrameType.refreshed);
      final value = ProtocolCodec.readRefreshed(
        harness.duplex.client.codec,
        refreshed!.payload,
      );
      expect(
        value.value?.expiresInMicroseconds,
        SessionLimits.expiresInCeilingMicroseconds,
      );
    });

    test('a wall clock that steps back while the validation runs does not make AUTHENTICATED carry more than 24 hours', () async {
      final validator = StallingValidator('member-no-expiry');
      final harness = SessionHarness.startReady(
        validator: validator,
        maximumCredentialLifetime: const Duration(hours: 24),
      );
      addTearDown(harness.dispose);
      await harness.writeHello();
      await harness.writeAuthenticate('member-no-expiry');
      expect((await harness.readControl())?.type, FrameType.hello);
      await validator.started.future;
      // The expiry is the cap from the moment the token was accepted; the clock then steps back five seconds.
      harness.time.advance(const Duration(seconds: -5));
      validator.release();
      final authenticated = await harness.readControl();
      expect(authenticated?.type, FrameType.authenticated);
      final value = harness.readAuthenticated(authenticated!);
      expect(
        value.expiresInMicroseconds,
        SessionLimits.expiresInCeilingMicroseconds,
        reason: 'clamped to the maximum credential lifetime, not 24 hours and 5 seconds',
      );
    });

    test('CredentialExpiry.expiresInMicroseconds validates ceiling and avoids signed 64-bit wraparound', () {
      const ceiling = Duration(
        microseconds: SessionLimits.expiresInCeilingMicroseconds,
      );
      final now = DateTime.utc(2026);
      final expiry = now.add(const Duration(seconds: 10));
      for (final bad in [
        Duration.zero,
        const Duration(microseconds: -1),
        const Duration(
          microseconds: SessionLimits.expiresInCeilingMicroseconds + 1,
        ),
      ]) {
        expect(
          () => CredentialExpiry.expiresInMicroseconds(expiry, now, bad),
          throwsA(
            isA<ArgumentError>().having((e) => e.name, 'name', 'ceiling'),
          ),
        );
      }
      expect(
        CredentialExpiry.expiresInMicroseconds(expiry, now, ceiling),
        10 * 1000 * 1000,
      );
      expect(CredentialExpiry.expiresInMicroseconds(now, now, ceiling), 0);
      final minDate = DateTime.utc(-271821, 4, 20);
      final maxDate = DateTime.utc(275760, 9, 13);
      expect(
        CredentialExpiry.expiresInMicroseconds(maxDate, minDate, ceiling),
        SessionLimits.expiresInCeilingMicroseconds,
      );
      expect(
        CredentialExpiry.expiresInMicroseconds(minDate, maxDate, ceiling),
        0,
      );
    });
  });

  group('Round-2 security hardening', () {
    test('sequential completed calls and refused OPEN calls leave no pending operation timers', () async {
      final harness = SessionHarness.startReady(
        terminalWriteDeadline: const Duration(seconds: 1),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      for (var i = 0; i < 100; i++) {
        final ok = await harness.openGet();
        expect((await harness.readStream(ok))?.type, FrameType.message);
        expect((await harness.readStream(ok))?.type, FrameType.end);
        final bad = await harness.openOperation('v1/no/such/operation');
        expect((await harness.readStream(bad))?.type, FrameType.problem);
      }
      await _settle();
      expect(harness.server.liveStreamCount, 0);
      expect(
        harness.time.pendingTimers,
        1,
        reason: 'only expiry timer remains',
      );
    });

    test('_expireChannel does not double-reset when a terminal write reset is already in flight', () async {
      final handler = _ChannelTriggerEndHandler();
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        wrapServer: (inner) =>
            recording = _RecordingSession(inner, holdReset: true),
      );
      harness.server.start();
      addTearDown(() async {
        if (!handler.release.isCompleted) {
          handler.release.complete();
        }
        recording.releaseReset();
        await harness.dispose();
      });
      await harness.handshake();
      final stream = await harness.openOperation('v1/items/client');
      await harness.writeEnd(stream);
      await handler.entered.future.timeout(const Duration(seconds: 2));
      for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity + 4; i++) {
        await harness.server.push('v1/items/notify', (codec, take) {
          late Uint8List encoded;
          ProtocolCodec.writeTick(codec, i, (bytes) => encoded = bytes);
          take(encoded);
          return WireReason.none;
        });
      }
      await _settle();
      // Start writeEnd first (deadline at 1,000 ms), then arm channel deadline 50 ms later (1,050 ms).
      handler.triggerEnd();
      await _settle();
      harness.time.advance(const Duration(milliseconds: 50));
      harness.server.endClientChannel('v1/items');
      await _settle();
      harness.time.advance(const Duration(milliseconds: 950));
      await recording.resetEntered.future.timeout(const Duration(seconds: 2));
      // While writeEnd's reset is still awaiting, advance past the channel deadline timer.
      harness.time.advance(const Duration(milliseconds: 100));
      await _settle();
      recording.releaseReset();
      await _settle();
      expect(
        recording.resets.where((c) => c == StreamResetCode.internalError),
        hasLength(1),
      );
    });

    test('_expireChannel does not reset after channel writeEnd already completed when timer callback fires late', () async {
      final handler = _ChannelTriggerEndHandler();
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        wrapServer: (inner) => recording = _RecordingSession(inner),
      );
      harness.server.start();
      addTearDown(() async {
        if (!handler.release.isCompleted) {
          handler.release.complete();
        }
        await harness.dispose();
      });
      await harness.handshake();
      final stream = await harness.openOperation('v1/items/client');
      await harness.writeEnd(stream);
      await handler.entered.future.timeout(const Duration(seconds: 2));
      for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
        await harness.server.push('v1/items/notify', (codec, take) {
          late Uint8List encoded;
          ProtocolCodec.writeTick(codec, i, (bytes) => encoded = bytes);
          take(encoded);
          return WireReason.none;
        });
      }
      await _settle();
      harness.server.endClientChannel('v1/items');
      await _settle();
      // Collect the channel deadline timer without firing it yet, then drain so writeEnd succeeds.
      harness.time.advance(const Duration(seconds: 1), invoke: false);
      while (true) {
        final frame = await harness.readStream(stream);
        if (frame?.type == FrameType.end) {
          break;
        }
      }
      // Invoke the already-collected timer callback before releasing the handler.
      harness.time.invokeQueued();
      await _settle();
      expect(recording.resets, isEmpty);
      expect(stream.peerReset, isNull);
    });

    test('_expireChannel does not cut off a re-judge endWithProblem on a demoted client channel', () async {
      final handler = _ChannelFillAndWaitCancelHandler();
      final harness = SessionHarness.startReady(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        rejudgeDeadline: const Duration(seconds: 5),
      );
      addTearDown(harness.dispose);
      await harness.handshake(token: 'member-promoted');
      final stream = await harness.openOperation('v1/alerts/client');
      await harness.writeEnd(stream);
      await handler.filled.future.timeout(const Duration(seconds: 2));
      await _settle();
      // Arm channel deadline (1 s) while hub has ended and queue is full (33 frames including terminal slot).
      harness.time.advance(const Duration(seconds: 150));
      harness.server.endClientChannel('v1/alerts');
      await _settle();
      // Demote before the 1 s channel deadline fires: re-judge has 5 s.
      await harness.writeRefresh('member-demoted');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      await _settle();
      harness.time.advance(const Duration(seconds: 2));
      await _settle();
      expect(
        stream.peerReset,
        isNull,
        reason: 're-judge deadline (5 s) owns the cancelled channel',
      );
      Problem? problem;
      for (var i = 0; i <= MemoryDuplexPair.streamFrameCapacity + 2; i++) {
        final frame = await harness.readStream(stream);
        if (frame == null) {
          break;
        }
        if (frame.type == FrameType.problem) {
          problem = harness.readProblem(frame);
          break;
        }
      }
      expect(problem?.status, 403);
      expect(problem?.title, 'forbidden');
    });

    for (final useDispose in [false, true]) {
      test(
        '${useDispose ? 'disposing' : 'closing'} while _writeChannel is blocked on PUSH cancels box.deadlineTimer and skips reset',
        () async {
          final harness = SessionHarness.startReady(
            withoutHandler: true,
            terminalWriteDeadline: const Duration(seconds: 1),
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final stream = await harness.openOperation('v1/items/client');
          await harness.writeEnd(stream);
          await _settle();
          for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity + 8; i++) {
            await harness.server.push('v1/items/notify', (codec, take) {
              late Uint8List encoded;
              ProtocolCodec.writeTick(codec, i, (bytes) => encoded = bytes);
              take(encoded);
              return WireReason.none;
            });
          }
          harness.server.endClientChannel('v1/items');
          await _settle();
          if (useDispose) {
            await harness.dispose();
          } else {
            await harness.server.revoke();
          }
          await _settle();
          expect(harness.time.pendingTimers, 0);
          expect(stream.peerReset, isNull);
          harness.time.advance(const Duration(seconds: 5));
          await _settle();
          expect(stream.peerReset, isNull);
        },
      );
    }

    test('non-terminal stream.write with failing caller abandon while queued does not leak unhandled zone error or reset', () async {
      final unhandled = <Object>[];
      await runZonedGuarded(() async {
        final handler = _QueuedNonTerminalAbandonHandler(fail: true);
        final harness = SessionHarness.startReady(
          handler: handler,
          terminalWriteDeadline: const Duration(seconds: 1),
        );
        try {
          await harness.handshake();
          final stream = await harness.openOperation('v1/items/watch/{id}', [
            OpenParameter('id', UuidSlotValue(itemId)),
          ]);
          await handler.done.future.timeout(const Duration(seconds: 2));
          await _settle();
          expect(handler.caught, isA<StateError>());
          expect(stream.peerReset, isNull);
        } finally {
          await harness.dispose();
        }
      }, (error, _) => unhandled.add(error));
      expect(unhandled, isEmpty);
    });

    test('non-terminal stream.write with normal caller abandon cancels mutex wait without resetting', () async {
      final handler = _QueuedNonTerminalAbandonHandler(fail: false);
      final harness = SessionHarness.startReady(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
      );
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/items/watch/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.done.future.timeout(const Duration(seconds: 2));
      await _settle();
      expect(handler.caught, isA<SessionCancelled>());
      expect(stream.peerReset, isNull);
    });

    test('_writeStreamProblem passes terminal: true to stream.write', () async {
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        wrapServer: (inner) => recording = _RecordingSession(inner),
      );
      harness.server.start();
      addTearDown(harness.dispose);
      await harness.handshake();
      final stream = await harness.openOperation('v1/no/such/operation');
      expect((await harness.readStream(stream))?.type, FrameType.problem);
      expect(recording.problemWriteTerminalFlags, [true]);
    });

    test('endWithProblem with deadline <= Duration.zero resets internal-error immediately without writing PROBLEM', () async {
      final catalog = DeskCatalog();
      final op = catalog.tryGet('v1/items/get/{id}')!;
      for (final deadline in [
        Duration.zero,
        const Duration(microseconds: -1),
      ]) {
        final pair = MemoryDuplexPair();
        final client = await pair.client.openStream();
        final server = await pair.server.acceptStreams().first;
        final clock = FakeSessionClock(harnessStart);
        final call = OperationCall(
          operation: op,
          open: Open(op.key, [OpenParameter('id', UuidSlotValue(itemId))]),
          principal: SessionPrincipal(
            subject: 's1',
            issuer: FixtureValidator.issuer,
            roles: const ['member'],
            issuedAt: harnessStart,
          ),
          stream: server,
          codec: pair.server.codec,
          transport: pair.server.transport,
          clock: clock,
        );
        await call.endWithProblem(
          ProblemCodes.forbidden,
          clock: clock,
          deadline: deadline,
          sessionEnded: Completer<void>().future,
          sessionIsEnding: () => false,
          handlerDone: Future<void>.value(),
        );
        expect(client.peerReset, StreamResetCode.internalError);
        expect(await client.read(), isNull);
        expect(clock.pendingTimers, 0);
      }
    });

    test('client channel monotonic deadlineTimer prevents backward wall-clock jump from stretching client-too-slow past 1x terminalWriteDeadline', () async {
      final clock = _SplitClock(harnessStart);
      final pair = MemoryDuplexPair();
      final recording = _RecordingSession(
        pair.server,
        holdFrame: FrameType.problem,
      );
      final server = SessionServer(
        transport: recording,
        options: SessionOptions(maxSessions: 1, clock: clock),
        validator: FixtureValidator(),
        catalog: DeskCatalog(),
      )..start();
      addTearDown(() async {
        recording.releaseWrite();
        await server.dispose();
      });
      await pair.client.control.write(
        FrameBytes.encodePayload(
          FrameType.hello,
          pair.client.codec,
          (take) => ProtocolCodec.writeHello(
            pair.client.codec,
            const Hello('2.1'),
            take,
          ),
        ),
      );
      await pair.client.control.write(
        FrameBytes.encodePayload(
          FrameType.authenticate,
          pair.client.codec,
          (take) => ProtocolCodec.writeAuthenticate(
            pair.client.codec,
            const Authenticate('member'),
            take,
          ),
        ),
      );
      await pair.client.control.read();
      await pair.client.control.read();
      await _settle();
      final stream = await pair.client.openStream();
      await stream.write(
        FrameBytes.encodePayload(
          FrameType.open,
          pair.client.codec,
          (take) => ProtocolCodec.writeOpen(
            pair.client.codec,
            const Open('v1/items/client', []),
            take,
          ),
        ),
      );
      await stream.write(FrameBytes.encode(SessionFrame.end));
      await _settle();
      var pushed = 0;
      for (var i = 0; i <= SessionLimits.clientChannelQueueCalls + 64; i++) {
        final result = await server.push('v1/items/notify', (codec, take) {
          late Uint8List encoded;
          ProtocolCodec.writeTick(codec, i, (bytes) => encoded = bytes);
          take(encoded);
          return WireReason.none;
        });
        if (result == ClientPushResult.closed) {
          break;
        }
        pushed++;
      }
      // Spend 3 s monotonic, then rewind UTC wall clock by 10 s.
      clock
        ..advance(const Duration(seconds: 3))
        ..rewindUtc(const Duration(seconds: 10));
      for (var i = 0; i < pushed; i++) {
        expect(await stream.read(), isNotNull);
      }
      await recording.writeEntered.future.timeout(const Duration(seconds: 2));
      await _settle();
      // Only 2 s remain of the original 5 s monotonic channel deadline.
      clock.advance(const Duration(milliseconds: 1999));
      await _settle();
      expect(stream.peerReset, isNull);
      clock.advance(const Duration(milliseconds: 1));
      await _settle();
      expect(
        stream.peerReset,
        StreamResetCode.internalError,
        reason: 'must reset at 5 s monotonic total, not 8 s',
      );
    });

    test('peer close cancels terminal-write timers before awaiting datagrams.cancel()', () async {
      final handler = _EndBehindAFullQueue();
      late _RecordingSession recording;
      final harness = SessionHarness.create(
        handler: handler,
        terminalWriteDeadline: const Duration(seconds: 1),
        wrapServer: (inner) => recording = _RecordingSession(
          inner,
          holdFrame: FrameType.problem,
          holdDatagramCancel: true,
        ),
      );
      harness.server.start();
      addTearDown(() async {
        recording
          ..releaseWrite()
          ..releaseDatagramCancel();
        await harness.dispose();
      });
      await harness.handshake();
      final endStream = await harness.openOperation('v1/items/watch/{id}', [
        OpenParameter('id', UuidSlotValue(itemId)),
      ]);
      await handler.endWritten.future.timeout(const Duration(seconds: 2));
      final probStream = await harness.openOperation('v1/no/such/operation');
      await recording.writeEntered.future.timeout(const Duration(seconds: 2));
      await _settle();

      await harness.duplex.client.close(SessionCloseCode.goingAway);
      await recording.datagramCancelEntered.future.timeout(
        const Duration(seconds: 2),
      );
      await _settle();
      expect(harness.time.pendingTimers, 0);
      harness.time.advance(const Duration(seconds: 5));
      await _settle();
      expect(endStream.peerReset, isNull);
      expect(probStream.peerReset, isNull);
      recording.releaseDatagramCancel();
    });

    test('OperationCall constructor validates terminalWriteDeadline bounds (OT-SES-944)', () async {
      final catalog = DeskCatalog();
      final op = catalog.tryGet('v1/items/get/{id}')!;
      final pair = MemoryDuplexPair();
      await pair.client.openStream();
      final server = await pair.server.acceptStreams().first;
      final principal = SessionPrincipal(
        subject: 's1',
        issuer: FixtureValidator.issuer,
        roles: const ['member'],
        issuedAt: harnessStart,
      );
      OperationCall build(Duration deadline) => OperationCall(
        operation: op,
        open: Open(op.key, [OpenParameter('id', UuidSlotValue(itemId))]),
        principal: principal,
        stream: server,
        codec: pair.server.codec,
        transport: pair.server.transport,
        terminalWriteDeadline: deadline,
      );
      for (final bad in [
        Duration.zero,
        const Duration(microseconds: -1),
        const Duration(
          microseconds:
              SessionLimits.terminalWriteDeadlineCeilingSeconds * 1000000 + 1,
        ),
      ]) {
        expect(
          () => build(bad),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.name,
              'name',
              'terminalWriteDeadline',
            ),
          ),
        );
      }
      expect(() => build(const Duration(microseconds: 1)), returnsNormally);
      expect(() => build(const Duration(seconds: 30)), returnsNormally);
    });

    for (final stuck in [false, true]) {
      test(
        'Round-3: _expireChannel before _rejudgeLive visits snapshotted channel (${stuck ? 'stuck' : 'returning'} handler) does not write PROBLEM 403 or double-reset',
        () async {
          final handler = _ChannelSnapshotRaceHandler(stuck: stuck);
          late _RecordingSession recording;
          late HoldingControlSession holding;
          final harness = SessionHarness.create(
            handler: handler,
            terminalWriteDeadline: const Duration(seconds: 1),
            rejudgeDeadline: const Duration(seconds: 5),
            wrapServer: (inner) {
              recording = _RecordingSession(inner);
              return holding = HoldingControlSession(
                recording,
                FrameType.refreshed,
              );
            },
          )..server.start();
          addTearDown(() async {
            if (!handler.release.isCompleted) {
              handler.release.complete();
            }
            holding.release();
            await harness.dispose();
          });
          await harness.handshake(token: 'member-promoted');
          final stream = await harness.openOperation('v1/alerts/client');
          await harness.writeEnd(stream);
          await handler.entered.future.timeout(const Duration(seconds: 2));
          for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity + 4; i++) {
            expect(
              await harness.server.push('v1/alerts/alert', (codec, take) {
                late Uint8List encoded;
                ProtocolCodec.writeTick(codec, i, (bytes) => encoded = bytes);
                take(encoded);
                return WireReason.none;
              }),
              ClientPushResult.queued,
            );
          }
          await _settle();
          harness.time.advance(const Duration(seconds: 150));
          harness.server.endClientChannel('v1/alerts');
          await _settle();
          // Send a demoting REFRESH; pause while writing REFRESHED after `_live` was snapshotted and before `_rejudgeLive` runs.
          await harness.writeRefresh('member-demoted');
          await holding.entered.timeout(const Duration(seconds: 2));
          // Expire the channel before `_rejudgeLive` visits it.
          harness.time.advance(const Duration(seconds: 1));
          await _settle();
          expect(stream.peerReset, StreamResetCode.internalError);
          expect(handler.call.isEnded, isTrue);
          // Resume `_handleRefresh` so `_rejudgeLive` visits the snapshotted channel entry.
          holding.release();
          expect((await harness.readControl())?.type, FrameType.refreshed);
          await _settle();
          expect(
            recording.problemWritesAfterReset,
            0,
            reason: 'no PROBLEM 403 may be written after _expireChannel reset',
          );
          expect(
            harness.time.pendingTimers,
            1,
            reason: 'only the session expiry timer remains (no rejudge timer)',
          );
          harness.time.advance(const Duration(seconds: 5));
          await _settle();
          expect(
            recording.resets.where((c) => c == StreamResetCode.internalError),
            hasLength(1),
            reason: 'must not reset internal-error a second time',
          );
        },
      );
    }
  });
}

final class _FullWithTerminalSlotHandler implements OperationHandler {
  final Completer<void> filled = Completer<void>();

  @override
  Future<void> handle(OperationCall call) async {
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      late Uint8List payload;
      ProtocolCodec.writeTick(call.codec, i, (bytes) => payload = bytes);
      await call.writeMessage(payload);
    }
    late Uint8List extra;
    ProtocolCodec.writeTick(
      call.codec,
      MemoryDuplexPair.streamFrameCapacity,
      (bytes) => extra = bytes,
    );
    await call.stream.write(
      FrameBytes.encode(SessionFrame(FrameType.message, extra)),
      terminal: true,
    );
    filled.complete();
    await call.cancellation;
  }
}

final class _BlockedWriteAndTerminalHandler implements OperationHandler {
  _BlockedWriteAndTerminalHandler({required this.useProblem});

  final bool useProblem;
  final Completer<void> queued = Completer<void>();
  final Completer<void> releaseFirst = Completer<void>();
  final Completer<void> releaseOthers = Completer<void>();
  late OperationCall call;
  bool messageCancelled = false;
  bool terminalCancelled = false;
  bool laterStreamWriteRefused = false;
  bool laterFinishRefused = false;
  bool _first = true;

  @override
  Future<void> handle(OperationCall operation) async {
    if (!_first) {
      await Future.any<void>([releaseOthers.future, operation.cancellation]);
      return;
    }
    _first = false;
    call = operation;
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      late Uint8List payload;
      ProtocolCodec.writeTick(operation.codec, i, (bytes) => payload = bytes);
      await operation.writeMessage(payload);
    }
    late Uint8List blockedPayload;
    ProtocolCodec.writeTick(
      operation.codec,
      99,
      (bytes) => blockedPayload = bytes,
    );
    final blocked = operation
        .writeMessage(blockedPayload)
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stackTrace) {
            if (error is SessionCancelled) {
              messageCancelled = true;
              return;
            }
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    final terminal =
        (useProblem
                ? operation.writeProblem(ProblemCodes.internalError)
                : operation.writeEnd())
            .then<void>(
              (_) {},
              onError: (Object error, StackTrace stackTrace) {
                if (error is SessionCancelled) {
                  terminalCancelled = true;
                  return;
                }
                Error.throwWithStackTrace(error, stackTrace);
              },
            );
    queued.complete();
    await Future.wait([blocked, terminal]);
    try {
      await operation.stream.write(
        FrameBytes.encode(SessionFrame(FrameType.message, blockedPayload)),
      );
    } on SessionCancelled {
      laterStreamWriteRefused = true;
    }
    try {
      await operation.stream.finish();
    } on SessionCancelled {
      laterFinishRefused = true;
    }
    await releaseFirst.future;
  }
}

final class _ChannelTriggerEndHandler implements OperationHandler {
  final Completer<void> entered = Completer<void>();
  final Completer<void> release = Completer<void>();
  final Completer<void> _end = Completer<void>();
  late OperationCall call;
  bool endCancelled = false;
  bool _first = true;

  void triggerEnd() {
    if (!_end.isCompleted) {
      _end.complete();
    }
  }

  @override
  Future<void> handle(OperationCall operation) async {
    if (!_first) {
      await operation.cancellation;
      return;
    }
    _first = false;
    call = operation;
    entered.complete();
    await _end.future;
    try {
      await operation.writeEnd();
    } on SessionCancelled {
      endCancelled = true;
    }
    await release.future;
  }
}

final class _FailingAbandonHandler implements OperationHandler {
  _FailingAbandonHandler({required this.terminal});

  final bool terminal;
  final Completer<void> waiting = Completer<void>();
  final Completer<void> done = Completer<void>();
  final Completer<void> _abandon = Completer<void>();
  Object? caught;

  void fail() => _abandon.completeError(StateError('caller abandon failed'));

  @override
  Future<void> handle(OperationCall call) async {
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      late Uint8List payload;
      ProtocolCodec.writeTick(call.codec, i, (bytes) => payload = bytes);
      await call.writeMessage(payload);
    }
    if (terminal) {
      late Uint8List extra;
      ProtocolCodec.writeTick(
        call.codec,
        MemoryDuplexPair.streamFrameCapacity,
        (bytes) => extra = bytes,
      );
      await call.stream.write(
        FrameBytes.encode(SessionFrame(FrameType.message, extra)),
        terminal: true,
      );
    }
    waiting.complete();
    final frame = terminal
        ? FrameBytes.encodePayload(
            FrameType.problem,
            call.codec,
            (take) => ProtocolCodec.writeProblem(
              call.codec,
              ProblemCodes.internalError,
              take,
            ),
          )
        : FrameBytes.encode(SessionFrame.end);
    try {
      await call.stream.write(
        frame,
        terminal: terminal,
        abandon: _abandon.future,
      );
    } on Object catch (error) {
      caught = error;
    } finally {
      done.complete();
    }
  }
}

final class _RecordingSession extends ForwardingDuplexSession {
  _RecordingSession(
    super.inner, {
    this.holdFrame,
    this.holdReset = false,
    this.holdDatagramCancel = false,
  });

  final FrameType? holdFrame;
  final bool holdReset;
  final bool holdDatagramCancel;
  final List<StreamResetCode> resets = [];
  final List<bool> problemWriteTerminalFlags = [];
  int problemWritesAfterReset = 0;
  final Completer<void> writeEntered = Completer<void>();
  final Completer<void> _writeGate = Completer<void>();
  final Completer<void> resetEntered = Completer<void>();
  final Completer<void> _resetGate = Completer<void>();
  final Completer<void> datagramCancelEntered = Completer<void>();
  final Completer<void> _datagramCancelGate = Completer<void>();
  StreamController<Uint8List>? _datagrams;

  void releaseWrite() {
    if (!_writeGate.isCompleted) {
      _writeGate.complete();
    }
  }

  void releaseReset() {
    if (!_resetGate.isCompleted) {
      _resetGate.complete();
    }
  }

  void releaseDatagramCancel() {
    if (!_datagramCancelGate.isCompleted) {
      _datagramCancelGate.complete();
    }
  }

  @override
  Stream<Uint8List> get datagrams {
    if (!holdDatagramCancel) {
      return inner.datagrams;
    }
    _datagrams ??= StreamController<Uint8List>(
      onCancel: () {
        if (!datagramCancelEntered.isCompleted) {
          datagramCancelEntered.complete();
        }
        return _datagramCancelGate.future;
      },
    );
    return _datagrams!.stream;
  }

  @override
  Stream<DuplexStream> acceptStreams() =>
      inner.acceptStreams().map((stream) => _RecordingStream(stream, this));
}

final class _RecordingStream extends ForwardingDuplexStream {
  _RecordingStream(super.inner, this._session);

  final _RecordingSession _session;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) async {
    if (frame.isNotEmpty && frame[0] == FrameType.problem.wire) {
      _session.problemWriteTerminalFlags.add(terminal);
      if (_session.resets.isNotEmpty) {
        _session.problemWritesAfterReset++;
      }
    }
    final held = _session.holdFrame;
    if (held != null && frame.isNotEmpty && frame[0] == held.wire) {
      if (!_session.writeEntered.isCompleted) {
        _session.writeEntered.complete();
      }
      // Stay pending until `abandon` fires or the test releases the gate, so tests strictly verify abandon wiring.
      final winner = await Future.any<Object>([
        _session._writeGate.future.then<Object>((_) => const _ClosedMark()),
        ?abandon?.then<Object>((_) => const _AbandonedMark()),
      ]);
      if (winner is _AbandonedMark) {
        throw const SessionCancelled();
      }
      throw StateError('The session is closed.');
    }
    return super.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<void> reset(StreamResetCode code) async {
    _session.resets.add(code);
    if (_session.holdReset && code == StreamResetCode.internalError) {
      if (!_session.resetEntered.isCompleted) {
        _session.resetEntered.complete();
      }
      await _session._resetGate.future;
    }
    return super.reset(code);
  }
}

final class _ClosedMark {
  const _ClosedMark();
}

final class _AbandonedMark {
  const _AbandonedMark();
}

final class _ChannelFillAndWaitCancelHandler implements OperationHandler {
  final Completer<void> filled = Completer<void>();

  @override
  Future<void> handle(OperationCall call) async {
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      late Uint8List payload;
      ProtocolCodec.writeTick(call.codec, i, (bytes) => payload = bytes);
      await call.writePush('v1/alerts/alert', payload);
    }
    late Uint8List extra;
    ProtocolCodec.writeTick(
      call.codec,
      MemoryDuplexPair.streamFrameCapacity,
      (bytes) => extra = bytes,
    );
    await call.stream.write(
      FrameBytes.encode(SessionFrame(FrameType.message, extra)),
      terminal: true,
    );
    filled.complete();
    await call.cancellation;
  }
}

final class _QueuedNonTerminalAbandonHandler implements OperationHandler {
  _QueuedNonTerminalAbandonHandler({required this.fail});

  final bool fail;
  final Completer<void> done = Completer<void>();
  Object? caught;

  @override
  Future<void> handle(OperationCall call) async {
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      late Uint8List payload;
      ProtocolCodec.writeTick(call.codec, i, (bytes) => payload = bytes);
      await call.writeMessage(payload);
    }
    late Uint8List payload;
    ProtocolCodec.writeTick(call.codec, 99, (bytes) => payload = bytes);
    // Holds the write mutex without being awaited while the second non-terminal write queues behind it.
    unawaited(
      call.writeMessage(payload).catchError((Object _, StackTrace _) {}),
    );
    final abandon = Completer<void>();
    final queued = call.stream.write(
      FrameBytes.encode(SessionFrame(FrameType.message, payload)),
      abandon: abandon.future,
    );
    await _settle();
    if (fail) {
      abandon.completeError(StateError('non-terminal abandon failed'));
    } else {
      abandon.complete();
    }
    try {
      await queued;
    } on Object catch (error) {
      caught = error;
    } finally {
      done.complete();
    }
    await call.cancellation;
  }
}

/// A clock whose timers follow a monotonic offset while [utcNow] can step backward.
final class _SplitClock implements SessionClock {
  _SplitClock(this._utcNow);

  DateTime _utcNow;
  Duration _monotonic = Duration.zero;
  final List<_SplitTimer> _timers = [];

  @override
  DateTime get utcNow => _utcNow;

  void advance(Duration delta) {
    _monotonic += delta;
    _utcNow = _utcNow.add(delta);
    final due = <void Function()>[];
    for (final timer in List<_SplitTimer>.of(_timers)) {
      if (!timer.cancelled && timer.due <= _monotonic) {
        timer.cancelled = true;
        due.add(timer.callback);
      }
    }
    for (final callback in due) {
      callback();
    }
  }

  void rewindUtc(Duration delta) {
    _utcNow = _utcNow.subtract(delta);
  }

  @override
  SessionTimer schedule(Duration delay, void Function() callback) {
    final effective = delay < Duration.zero ? Duration.zero : delay;
    final timer = _SplitTimer(_monotonic + effective, callback);
    _timers.add(timer);
    return timer;
  }
}

final class _SplitTimer implements SessionTimer {
  _SplitTimer(this.due, this.callback);

  final Duration due;
  final void Function() callback;
  bool cancelled = false;

  @override
  void cancel() {
    cancelled = true;
  }
}

final class _ChannelSnapshotRaceHandler implements OperationHandler {
  _ChannelSnapshotRaceHandler({required this.stuck});

  final bool stuck;
  final Completer<void> entered = Completer<void>();
  final Completer<void> release = Completer<void>();
  late OperationCall call;

  @override
  Future<void> handle(OperationCall operation) async {
    call = operation;
    entered.complete();
    if (stuck) {
      await release.future;
      return;
    }
    await operation.cancellation;
  }
}

/// Accepts the handshake token as the fixture does and, for the refresh token, answers a newer `iat` and no expiry once released.
final class _SlowNoExpiryOnRefresh implements CredentialValidator {
  final FixtureValidator _inner = FixtureValidator();
  final Completer<void> started = Completer<void>();
  final Completer<void> _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    if (token != 'member-renewed-no-expiry') {
      return _inner.validate(token, now);
    }
    started.complete();
    await _gate.future;
    return CredentialValidation.accept(
      SessionPrincipal(
        subject: 's1',
        issuer: FixtureValidator.issuer,
        roles: const ['member'],
        issuedAt: now,
      ),
    );
  }
}
