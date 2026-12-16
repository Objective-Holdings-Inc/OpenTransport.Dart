// Detachable `onSessionEnd` abort-listener lifecycle and `OperationCall.isEnded` (OT-SES-944, OT-SES-241).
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

Future<void> _settle() async {
  for (var i = 0; i < 8; i++) {
    await pump();
  }
}

final class _CountingSessionEnd {
  final Set<void Function()> _listeners = <void Function()>{};
  int registrations = 0;
  bool ended = false;

  int get active => _listeners.length;

  void Function() register(void Function() listener) {
    registrations++;
    if (ended) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void trigger() {
    ended = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

final class _HoldResetStream extends ForwardingDuplexStream {
  _HoldResetStream(super.inner);

  final Completer<void> resetEntered = Completer<void>();
  final Completer<void> _gate = Completer<void>();

  void releaseReset() {
    if (!_gate.isCompleted) {
      _gate.complete();
    }
  }

  @override
  Future<void> reset(StreamResetCode code) async {
    if (!resetEntered.isCompleted) {
      resetEntered.complete();
    }
    await _gate.future;
    return super.reset(code);
  }
}

final class _CapturingAbandonStream extends ForwardingDuplexStream {
  _CapturingAbandonStream(super.inner);

  final List<Future<void>?> abandons = [];

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    abandons.add(abandon);
    return super.write(frame, terminal: terminal, abandon: abandon);
  }
}

void main() {
  final catalog = DeskCatalog();
  final op = catalog.tryGet('v1/items/get/{id}')!;
  final principal = SessionPrincipal(
    subject: 's1',
    issuer: FixtureValidator.issuer,
    roles: const ['member'],
    issuedAt: harnessStart,
  );

  Future<(DuplexStream, OperationCall)> makeCall({
    required _CountingSessionEnd sessionEnd,
    required FakeSessionClock clock,
    DuplexStream Function(DuplexStream)? wrap,
    Duration deadline = const Duration(seconds: 1),
  }) async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final raw = await pair.server.acceptStreams().first;
    final call = OperationCall(
      operation: op,
      open: Open(op.key, [OpenParameter('id', UuidSlotValue(itemId))]),
      principal: principal,
      stream: wrap == null ? raw : wrap(raw),
      codec: pair.server.codec,
      transport: pair.server.transport,
      clock: clock,
      terminalWriteDeadline: deadline,
      onSessionEnd: sessionEnd.register,
      sessionIsEnding: () => sessionEnd.ended,
    );
    return (client, call);
  }

  test('onSessionEnd detaches after sequential writeEnd, writeProblem, endWithProblem, and stream.write calls', () async {
    final sessionEnd = _CountingSessionEnd();
    final clock = FakeSessionClock(harnessStart);

    for (var i = 0; i < 10; i++) {
      final (_, endCall) = await makeCall(sessionEnd: sessionEnd, clock: clock);
      expect(endCall.isEnded, isFalse);
      await endCall.writeEnd();
      expect(endCall.isEnded, isTrue);
      expect(sessionEnd.active, 0);

      final (_, probCall) = await makeCall(
        sessionEnd: sessionEnd,
        clock: clock,
      );
      expect(probCall.isEnded, isFalse);
      await probCall.writeProblem(ProblemCodes.forbidden);
      expect(probCall.isEnded, isTrue);
      expect(sessionEnd.active, 0);

      final (_, ewpCall) = await makeCall(sessionEnd: sessionEnd, clock: clock);
      await ewpCall.endWithProblem(
        ProblemCodes.forbidden,
        clock: clock,
        deadline: const Duration(seconds: 1),
        sessionIsEnding: () => sessionEnd.ended,
        handlerDone: Future<void>.value(),
      );
      expect(ewpCall.isEnded, isTrue);
      expect(sessionEnd.active, 0);

      final (_, rawCall) = await makeCall(sessionEnd: sessionEnd, clock: clock);
      await rawCall.stream.write(FrameBytes.encode(SessionFrame.end));
      expect(sessionEnd.active, 0);

      final (_, rawTermCall) = await makeCall(
        sessionEnd: sessionEnd,
        clock: clock,
      );
      await rawTermCall.stream.write(
        FrameBytes.encodePayload(
          FrameType.problem,
          rawTermCall.codec,
          (take) => ProtocolCodec.writeProblem(
            rawTermCall.codec,
            ProblemCodes.internalError,
            take,
          ),
        ),
        terminal: true,
      );
      expect(sessionEnd.active, 0);
    }

    expect(sessionEnd.registrations, 50);
    expect(sessionEnd.active, 0);
    expect(clock.pendingTimers, 0);
  });

  test(
    'onSessionEnd aborts a stalled writeEnd without reset and detaches',
    () async {
      final sessionEnd = _CountingSessionEnd();
      final clock = FakeSessionClock(harnessStart);
      final (client, call) = await makeCall(
        sessionEnd: sessionEnd,
        clock: clock,
      );

      for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
        await call.writeMessage(Uint8List.fromList([i]));
      }
      final write = call.writeEnd();
      await _settle();
      expect(sessionEnd.active, 1);
      sessionEnd.trigger();
      await expectLater(write, throwsA(isA<SessionCancelled>()));
      expect(sessionEnd.active, 0);
      expect(clock.pendingTimers, 0);
      expect(client.peerReset, isNull);
    },
  );

  test('onSessionEnd firing synchronously at registration leaves no active listener or timer', () async {
    final sessionEnd = _CountingSessionEnd()..trigger();
    final clock = FakeSessionClock(harnessStart);
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;
    // sessionIsEnding deliberately returns false here to exercise synchronous trigger inside register().
    final call = OperationCall(
      operation: op,
      open: Open(op.key, [OpenParameter('id', UuidSlotValue(itemId))]),
      principal: principal,
      stream: server,
      codec: pair.server.codec,
      transport: pair.server.transport,
      clock: clock,
      terminalWriteDeadline: const Duration(seconds: 1),
      onSessionEnd: sessionEnd.register,
      sessionIsEnding: () => false,
    );
    await expectLater(call.writeEnd(), throwsA(isA<SessionCancelled>()));
    expect(sessionEnd.active, 0);
    expect(clock.pendingTimers, 0);
    expect(client.peerReset, isNull);
  });

  test('isEnded becomes true synchronously before awaiting reset on terminal deadline expiry', () async {
    final sessionEnd = _CountingSessionEnd();
    final clock = FakeSessionClock(harnessStart);
    late _HoldResetStream wrapped;
    final (_, call) = await makeCall(
      sessionEnd: sessionEnd,
      clock: clock,
      wrap: (raw) => wrapped = _HoldResetStream(raw),
    );
    addTearDown(wrapped.releaseReset);
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      await call.writeMessage(Uint8List.fromList([i]));
    }
    final write = call.writeEnd();
    await _settle();
    expect(call.isEnded, isFalse);
    clock.advance(const Duration(seconds: 1));
    await wrapped.resetEntered.future.timeout(const Duration(seconds: 2));
    expect(call.isEnded, isTrue);
    expect(call.isCancelled, isTrue);
    wrapped.releaseReset();
    await expectLater(write, throwsA(isA<SessionCancelled>()));
    expect(sessionEnd.active, 0);
  });

  test(
    'contended default writes abort with SessionCancelled on cancel()',
    () async {
      final sessionEnd = _CountingSessionEnd();
      final clock = FakeSessionClock(harnessStart);
      final (client, call) = await makeCall(
        sessionEnd: sessionEnd,
        clock: clock,
      );
      for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
        await call.writeMessage(Uint8List.fromList([i]));
      }
      final first = call.writeMessage(Uint8List.fromList([32]));
      final second = call.writeMessage(Uint8List.fromList([33]));
      final third = call.writePush('v1/items/notify', Uint8List.fromList([34]));
      await _settle();
      final checks = Future.wait([
        expectLater(first, throwsA(isA<SessionCancelled>())),
        expectLater(second, throwsA(isA<SessionCancelled>())),
        expectLater(third, throwsA(isA<SessionCancelled>())),
      ]);
      call.cancel();
      await checks;
      await expectLater(
        call.writeMessage(Uint8List.fromList([35])),
        throwsA(isA<SessionCancelled>()),
      );
      expect(client.peerReset, isNull);
      expect(sessionEnd.active, 0);
    },
  );

  test('uncontended, backpressured, contended, custom-abandon, and terminal: true writes use detached per-write abandon futures', () async {
    final sessionEnd = _CountingSessionEnd();
    final clock = FakeSessionClock(harnessStart);
    late _CapturingAbandonStream capturing;
    final (client, call) = await makeCall(
      sessionEnd: sessionEnd,
      clock: clock,
      wrap: (raw) => capturing = _CapturingAbandonStream(raw),
    );
    final frame = FrameBytes.encode(
      SessionFrame(FrameType.message, Uint8List.fromList([1])),
    );
    // Uncontended sequential + backpressured write that resumes once the peer reads.
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      await call.writeMessage(Uint8List.fromList([i]));
    }
    final backpressured = call.writeMessage(Uint8List.fromList([32]));
    await _settle();
    expect(await client.read(), isNotNull);
    await backpressured;
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      expect(await client.read(), isNotNull);
    }
    // Repeated uncontended, explicit-cancellation, contended, custom-abandon, and terminal: true writes.
    for (var i = 0; i < 20; i++) {
      await call.writeMessage(Uint8List.fromList([i & 0xff]));
      await call.stream.write(frame, abandon: call.cancellation);
      final a = call.writeMessage(Uint8List.fromList([(i + 1) & 0xff]));
      final b = call.writeMessage(Uint8List.fromList([(i + 2) & 0xff]));
      final c = call.stream.write(frame, abandon: Completer<void>().future);
      final d = call.stream.write(frame, terminal: true);
      await Future.wait([a, b, c, d]);
      for (var j = 0; j < 6; j++) {
        expect(await client.read(), isNotNull);
      }
    }
    final completedAbandons = List<Future<void>?>.of(capturing.abandons);
    expect(
      completedAbandons,
      hasLength(MemoryDuplexPair.streamFrameCapacity + 1 + 20 * 6),
    );
    var completed = 0;
    for (final abandon in completedAbandons) {
      expect(abandon, isNotNull);
      expect(identical(abandon, call.cancellation), isFalse);
      abandon!
          .then<void>(
            (_) => completed++,
            onError: (Object _, StackTrace _) => completed++,
          )
          .ignore();
    }
    // Leave one uncontended write in flight on a full queue; its abandon future must fire on cancel().
    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      await call.writeMessage(Uint8List.fromList([i]));
      final fillAbandon = capturing.abandons.last;
      expect(fillAbandon, isNotNull);
      expect(identical(fillAbandon, call.cancellation), isFalse);
      fillAbandon!
          .then<void>(
            (_) => completed++,
            onError: (Object _, StackTrace _) => completed++,
          )
          .ignore();
    }
    final inFlight = call.writeMessage(Uint8List.fromList([99]));
    await _settle();
    final inFlightAbandon = capturing.abandons.last;
    expect(inFlightAbandon, isNotNull);
    expect(identical(inFlightAbandon, call.cancellation), isFalse);
    var inFlightCompleted = false;
    inFlightAbandon!.then<void>((_) => inFlightCompleted = true).ignore();

    final inFlightCheck = expectLater(
      inFlight,
      throwsA(isA<SessionCancelled>()),
    );
    call.cancel();
    await inFlightCheck;
    await _settle();

    expect(
      completed,
      0,
      reason: 'detachCancel removes every completed write listener',
    );
    expect(
      inFlightCompleted,
      isTrue,
      reason:
          'the in-flight uncontended write abandon future completes on cancel',
    );
    expect(call.isCancelled, isTrue);
    expect(sessionEnd.active, 0);
    expect(clock.pendingTimers, 0);
    expect(client.peerReset, isNull);
    await expectLater(
      call.writeMessage(Uint8List.fromList([0])),
      throwsA(isA<SessionCancelled>()),
    );
  });

  test('cancellation before a failing caller abandon on queued non-terminal write throws SessionCancelled rather than the abandon error', () async {
    final unhandled = <Object>[];
    Object? blockerError;
    Object? queuedError;
    await runZonedGuarded(() async {
      final sessionEnd = _CountingSessionEnd();
      final clock = FakeSessionClock(harnessStart);
      final (client, call) = await makeCall(
        sessionEnd: sessionEnd,
        clock: clock,
      );
      for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
        await call.writeMessage(Uint8List.fromList([i]));
      }
      final blocker = call
          .writeMessage(Uint8List.fromList([32]))
          .then<void>(
            (_) {},
            onError: (Object e, StackTrace _) => blockerError = e,
          );
      final failing = Completer<void>();
      final queued = call.stream
          .write(
            FrameBytes.encode(
              SessionFrame(FrameType.message, Uint8List.fromList([33])),
            ),
            abandon: failing.future,
          )
          .then<void>(
            (_) {},
            onError: (Object e, StackTrace _) => queuedError = e,
          );
      await _settle();
      // Cancel first, then fail the caller's abandon future before the queued write resumes.
      call.cancel();
      failing.completeError(StateError('late abandon error'));
      await Future.wait([blocker, queued]);
      await _settle();
      expect(client.peerReset, isNull);
      expect(sessionEnd.active, 0);
    }, (error, _) => unhandled.add(error));
    expect(blockerError, isA<SessionCancelled>());
    expect(queuedError, isA<SessionCancelled>());
    expect(unhandled, isEmpty);
  });
}
