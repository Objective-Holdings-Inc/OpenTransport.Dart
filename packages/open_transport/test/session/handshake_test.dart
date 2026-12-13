@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/forwarding_session.dart';
import 'support/harness.dart';
import 'support/holding_session.dart';

void main() {
  test('OT-SES-200 first control frame must be HELLO', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeAuthenticate('member');
    await harness.waitClosed(SessionCloseCode.protocolViolation);
  });

  test('OT-SES-211 server answers HELLO before AUTHENTICATE', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello();
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    expect(harness.server.isReady, isFalse);
    await harness.writeAuthenticate('member');
    final authenticated = await harness.readControl();
    expect(authenticated?.type, FrameType.authenticated);
    await pump();
    expect(harness.server.isReady, isTrue);
  });

  test(
    'OT-SES-111 OT-SES-202 malformed HELLO version closes without answering',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.writeHello(version: '2.01');
      await harness.waitClosed(SessionCloseCode.protocolViolation);
      expect(harness.server.isReady, isFalse);
    },
  );

  test('OT-SES-210 version mismatch answers HELLO then closes', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello(version: '3.0');
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    await harness.waitClosed(SessionCloseCode.versionMismatch);
  });

  test('OT-SES-210 same major different minor is accepted', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello(version: '2.0');
    await harness.writeAuthenticate('member');
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    final authenticated = await harness.readControl();
    expect(authenticated?.type, FrameType.authenticated);
    await pump();
    expect(harness.server.isReady, isTrue);
  });

  test('OT-SES-221 refused token is 401 then unauthenticated close', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello();
    await harness.writeAuthenticate('refused');
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    final problem = await harness.readControl();
    expect(problem?.type, FrameType.problem);
    final body = harness.readProblem(problem!);
    expect(body.status, 401);
    expect(body.title, 'unauthenticated');
    await harness.waitClosed(SessionCloseCode.unauthenticated);
  });

  test('OT-SES-221 AUTHENTICATED expiresIn is three hundred seconds', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final authenticated = await harness.handshake();
    final body = harness.readAuthenticated(authenticated);
    expect(body.expiresInMicroseconds, 300000000);
    expect(harness.server.principal?.subject, 's1');
  });

  test('OT-SES-224 token without expiry gets the cap', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final authenticated = await harness.handshake(token: 'member-no-expiry');
    final body = harness.readAuthenticated(authenticated);
    expect(body.expiresInMicroseconds, 3600000000);
  });

  test('OT-SES-225 expiry grace above thirty seconds throws', () {
    expect(
      () => SessionOptions(expiryGrace: const Duration(seconds: 31)).validate(),
      throwsArgumentError,
    );
  });

  test('OT-SES-259 rejudgeDeadline must be greater than zero', () {
    expect(
      () => SessionOptions(rejudgeDeadline: Duration.zero).validate(),
      throwsArgumentError,
    );
    expect(
      () =>
          SessionOptions(rejudgeDeadline: const Duration(seconds: -1))
              .validate(),
      throwsArgumentError,
    );
  });

  test('OT-SES-259 rejudgeDeadline above thirty seconds throws', () {
    expect(
      () =>
          SessionOptions(rejudgeDeadline: const Duration(seconds: 31))
              .validate(),
      throwsArgumentError,
    );
  });

  test('OT-SES-259 rejudgeDeadline MaxValue throws before serve', () {
    expect(
      () =>
          SessionOptions(rejudgeDeadline: const Duration(days: 365 * 100))
              .validate(),
      throwsArgumentError,
    );
  });

  test(
    'OT-SES-259 rejudgeDeadline at the ceiling and above zero is accepted',
    () {
      SessionOptions(rejudgeDeadline: const Duration(seconds: 30)).validate();
      SessionOptions(rejudgeDeadline: const Duration(milliseconds: 1))
          .validate();
    },
  );

  test(
    'OT-SES-261 refreshValidationDeadline is above zero and at most 30 s',
    () {
      for (final bad in const [
        Duration.zero,
        Duration(seconds: -1),
        Duration(seconds: 31),
        Duration(days: 365 * 100),
      ]) {
        expect(
          () => SessionOptions(refreshValidationDeadline: bad).validate(),
          throwsArgumentError,
          reason: '$bad',
        );
      }
      SessionOptions().validate();
      SessionOptions(refreshValidationDeadline: const Duration(seconds: 30))
          .validate();
      SessionOptions(refreshValidationDeadline: const Duration(milliseconds: 1))
          .validate();
    },
  );

  test(
    'OT-SES-222 handshake timer is cancelled before AUTHENTICATED is written',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(const Duration(seconds: 10));
      await pump();
      expect(harness.server.isReady, isTrue);
      expect(harness.server.closeCode, isNull);
      expect(harness.duplex.server.closeCode, isNull);
    },
  );

  test('OT-SES-222 handshake timeout after ten seconds', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello();
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    harness.time.advance(const Duration(seconds: 10));
    await harness.waitClosed(SessionCloseCode.handshakeTimeout);
  });

  test('OT-SES-222 second AUTHENTICATE is frame order', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    await harness.writeAuthenticate('admin');
    await harness.waitClosed(SessionCloseCode.protocolViolation);
  });

  test('OT-SES-223 stream before ready is reset refused', () async {
    final hold = Completer<void>();
    final harness = SessionHarness.create(holdAuthentication: hold.future);
    addTearDown(harness.dispose);
    harness.server.start();
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    final hello = await harness.readControl();
    expect(hello?.type, FrameType.hello);
    final stream = await harness.openGet();
    await harness.waitPeerReset(stream, StreamResetCode.refused);
    expect(harness.handler.entered.isCompleted, isFalse);
    hold.complete();
    final authenticated = await harness.readControl();
    expect(authenticated?.type, FrameType.authenticated);
  });

  test('OT-SES-223 the read made while authentication is held is the next control read', () async {
    final hold = Completer<void>();
    late final _ReadCountingSession counting;
    final harness = SessionHarness.create(
      holdAuthentication: hold.future,
      wrapServer: (server) => counting = _ReadCountingSession(server),
    );
    addTearDown(harness.dispose);
    harness.server.start();
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    expect((await harness.readControl())?.type, FrameType.hello);
    await pump();
    hold.complete();
    expect((await harness.readControl())?.type, FrameType.authenticated);
    await pump();
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-renewed');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    expect(counting.mostPendingReads, 1);
  });

  test('OT-SES-222 a frame sent while AUTHENTICATED is being written is read, not lost (issue 36)', () async {
    final hold = Completer<void>();
    late final SessionHarness harness;
    harness = SessionHarness.create(
      holdAuthentication: hold.future,
      // The second control write is AUTHENTICATED: the client's next frame arrives before the control
      // loop has started its read.
      wrapServer: (server) => _ReadCountingSession(
        server,
        beforeWrite: (index) {
          if (index == 1) {
            unawaited(harness.writeAuthenticate('admin'));
          }
        },
      ),
    );
    addTearDown(harness.dispose);
    harness.server.start();
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    expect((await harness.readControl())?.type, FrameType.hello);
    await pump();
    hold.complete();
    expect((await harness.readControl())?.type, FrameType.authenticated);
    await harness.waitClosed(SessionCloseCode.protocolViolation);
  });

  // Issue 36's property, on every platform: a frame sent as the hold ends is answered, never lost. Which of two answers
  // it gets depends on the order of two continuations (see the next test): the server read it before AUTHENTICATED and
  // closes protocol-violation, or it reads AUTHENTICATED and the REFRESH is a frame of a ready session, answered with a
  // PROBLEM (409) on an open session. A lost frame would be neither, and the read below would time out.
  test('OT-SES-222 a frame sent as the hold ends is answered, never lost (issue 36)', () async {
    final hold = Completer<void>();
    final harness = SessionHarness.create(holdAuthentication: hold.future);
    addTearDown(harness.dispose);
    harness.server.start();
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    expect((await harness.readControl())?.type, FrameType.hello);
    await pump();
    hold.complete();
    await harness.writeRefresh('member-renewed');
    final first = await harness.readControl();
    if (first == null) {
      await harness.waitClosed(SessionCloseCode.protocolViolation);
      return;
    }
    expect(first.type, FrameType.authenticated);
    final answer = await harness.readControl();
    expect(answer?.type, FrameType.problem);
    expect(harness.readProblem(answer!).status, 409);
    expect(harness.server.closeCode, isNull);
  });

  // VM only. The test writes the REFRESH right after it completes the hold, and the branch under test needs the server to
  // read that frame before it resumes from the hold. Which of the two comes first is the scheduler's order: on the VM the
  // write comes first, on dart2wasm the server has already sent AUTHENTICATED, and the REFRESH is a normal frame of a
  // ready session (the server answers PROBLEM 409 and stays open, as a probe on dart2wasm showed); the test above keeps the property on wasm. Neither
  // order is wrong, so the test cannot be portable; the frame during the hold is walked on both platforms above.
  test(
    'OT-SES-222 a frame sent in the turn the hold ends is judged, not lost (issue 36)',
    testOn: 'vm',
    () async {
      final hold = Completer<void>();
      final harness = SessionHarness.create(holdAuthentication: hold.future);
      addTearDown(harness.dispose);
      harness.server.start();
      await harness.writeHello();
      await harness.writeAuthenticate('member');
      expect((await harness.readControl())?.type, FrameType.hello);
      await pump();
      hold.complete();
      await harness.writeRefresh('member-renewed');
      await harness.waitClosed(SessionCloseCode.protocolViolation);
    },
  );

  test('OT-SES-222 the handshake budget passing in the turn the hold ends is judged (issue 72)', () async {
    final hold = Completer<void>();
    final harness = SessionHarness.create(holdAuthentication: hold.future);
    addTearDown(harness.dispose);
    harness.server.start();
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    expect((await harness.readControl())?.type, FrameType.hello);
    await pump();
    hold.complete();
    harness.time.advance(const Duration(seconds: 10));
    await harness.waitClosed(SessionCloseCode.handshakeTimeout);
    expect(harness.server.isReady, isFalse);
  });

  test('OT-SES-020 datagram closes protocol-violation', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    await harness.duplex.client.sendDatagram(Uint8List.fromList([1]));
    await harness.waitClosed(SessionCloseCode.protocolViolation);
  });

  test('OT-SES-200 HELLO on an operation stream closes the session', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.duplex.client.openStream();
    await stream.write(
      FrameBytes.encodePayload(
        FrameType.hello,
        harness.duplex.client.codec,
        (take) => ProtocolCodec.writeHello(
          harness.duplex.client.codec,
          const Hello('2.1'),
          take,
        ),
      ),
    );
    await harness.waitClosed(SessionCloseCode.protocolViolation);
  });

  test('OT-SES-225 session closes auth-expired at expiry plus grace', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 305));
    await harness.waitClosed(SessionCloseCode.authExpired);
  });

  // A peer that never lets the AUTHENTICATED write finish (no flow-control credit) must not get a
  // session that outlives its credential: the expiry timer is armed before that write, not after
  // it, so the session ends at expiry plus grace. No stream is served in that window (OT-SES-223).
  test('OT-SES-225 a session whose AUTHENTICATED write never finishes still '
      'closes auth-expired', () async {
    late final HoldingControlSession held;
    final harness = SessionHarness.create(
      wrapServer: (server) =>
          held = HoldingControlSession(server, FrameType.authenticated),
    );
    harness.server.start();
    addTearDown(harness.dispose);
    addTearDown(held.release);
    await harness.writeHello();
    expect((await harness.readControl())?.type, FrameType.hello);
    await harness.writeAuthenticate('member');
    await held.entered.timeout(const Duration(seconds: 2));

    harness.time.advance(const Duration(seconds: 305));
    await harness.waitClosed(SessionCloseCode.authExpired);
  });

  test(
    'OT-SES-223 a stream that arrives while the AUTHENTICATED write is '
    'pending is reset refused, and one after it is served (issue 90)',
    () async {
      late final HoldingControlSession held;
      final harness = SessionHarness.create(
        wrapServer: (server) =>
            held = HoldingControlSession(server, FrameType.authenticated),
      );
      harness.server.start();
      addTearDown(harness.dispose);
      addTearDown(held.release);
      await harness.writeHello();
      expect((await harness.readControl())?.type, FrameType.hello);
      await harness.writeAuthenticate('member');
      await held.entered.timeout(const Duration(seconds: 2));
      expect(harness.server.isReady, isFalse);

      final early = await harness.openGet();
      await harness.waitPeerReset(early, StreamResetCode.refused);
      expect(harness.handler.entered.isCompleted, isFalse);
      expect(harness.server.liveStreamCount, 0);

      held.release();
      expect((await harness.readControl())?.type, FrameType.authenticated);
      await pump();
      expect(harness.server.isReady, isTrue);
      final get = await harness.openGet();
      expect((await harness.readStream(get))?.type, FrameType.message);
    },
  );

  test(
    'OT-SES-225 a stream that arrives while an auth-expired close is pending '
    'is reset refused, though the transport still accepts streams (issue 91)',
    () async {
      late final HoldingCloseSession held;
      final harness = SessionHarness.create(
        wrapServer: (server) => held = HoldingCloseSession(server),
      );
      harness.server.start();
      addTearDown(harness.dispose);
      addTearDown(held.release);
      await harness.handshake();

      unawaited(harness.server.revoke());
      await held.entered.timeout(const Duration(seconds: 2));
      final late = await harness.openGet();
      await harness.waitPeerReset(late, StreamResetCode.refused);
      expect(harness.handler.entered.isCompleted, isFalse);
      expect(harness.server.liveStreamCount, 0);
    },
  );

  test('OT-SES-225 an OPEN that arrives after an auth-expired close began is '
      'refused, though its stream was admitted before (issue 91)', () async {
    late final HoldingCloseSession held;
    final harness = SessionHarness.create(
      wrapServer: (server) => held = HoldingCloseSession(server),
    );
    harness.server.start();
    addTearDown(harness.dispose);
    addTearDown(held.release);
    await harness.handshake();
    final admitted = await harness.duplex.client.openStream();
    await pump();

    unawaited(harness.server.revoke());
    await held.entered.timeout(const Duration(seconds: 2));
    await harness.writeOpen(admitted, 'v1/items/get/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await harness.waitPeerReset(admitted, StreamResetCode.refused);
    expect(harness.handler.entered.isCompleted, isFalse);
  });

  test(
    'OT-SES-225 a stream that arrives after expiry plus grace is refused and '
    'closes auth-expired, though the expiry timer has not run (issue 91)',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      // The timer is late (a suspended host): the clock is past the deadline and the callback waits.
      harness.time.advance(const Duration(seconds: 305), invoke: false);
      final late = await harness.openGet();
      await harness.waitPeerReset(late, StreamResetCode.refused);
      expect(harness.handler.entered.isCompleted, isFalse);
      await harness.waitClosed(SessionCloseCode.authExpired);
    },
  );

  test('OT-SES-223 a stream opened as soon as AUTHENTICATED is read is '
      'served (issue 90)', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello();
    await harness.writeAuthenticate('member');
    expect((await harness.readControl())?.type, FrameType.hello);
    expect((await harness.readControl())?.type, FrameType.authenticated);
    final get = await harness.openGet();
    expect((await harness.readStream(get))?.type, FrameType.message);
  });

  test('OT-SES-231 disposing the server closes the session going-away, so a '
      'running handler is not left on an open session (issue 91)', () async {
    final harness = SessionHarness.startReady();
    await harness.handshake();
    harness.handler.holds['v1/items/get/{id}'] = Completer<void>();
    await harness.openGet();
    await harness.handler.entered.future.timeout(const Duration(seconds: 2));

    await harness.dispose();
    expect(harness.duplex.server.closeCode, SessionCloseCode.goingAway);
    expect(harness.duplex.client.closeCode, SessionCloseCode.goingAway);
  });

  test('OT-SES-231 disposing the server during a held AUTHENTICATED write '
      'ends the write and the run without an error (issue 91)', () async {
    late final HoldingControlSession held;
    final harness = SessionHarness.create(
      wrapServer: (server) =>
          held = HoldingControlSession(server, FrameType.authenticated),
    );
    harness.server.start();
    addTearDown(held.release);
    await harness.writeHello();
    expect((await harness.readControl())?.type, FrameType.hello);
    await harness.writeAuthenticate('member');
    await held.entered.timeout(const Duration(seconds: 2));

    await harness.dispose().timeout(const Duration(seconds: 2));
    expect(harness.duplex.server.closeCode, SessionCloseCode.goingAway);
  });

  test('OT-SES-231 dispose ends the run when the transport close throws, and '
      'the error reaches the caller (issue 91)', () async {
    late final ThrowingCloseSession session;
    final harness = SessionHarness.create(
      wrapServer: (server) => session = ThrowingCloseSession(server),
    );
    harness.server.start();
    await harness.handshake();

    await expectLater(harness.dispose(), throwsStateError);
    expect(session.cancelPendingCalls, greaterThan(0));
    await pump();
    expect(harness.time.pendingTimers, 0);
  });

  test('OT-SES-231 dispose completes when the transport close completes '
      '(issue 91)', () async {
    late final HoldingCloseSession held;
    final harness = SessionHarness.create(
      wrapServer: (server) => held = HoldingCloseSession(server),
    );
    harness.server.start();
    addTearDown(held.release);
    await harness.handshake();

    var disposed = false;
    final disposing = harness.dispose().then((_) => disposed = true);
    await held.entered.timeout(const Duration(seconds: 2));
    await pump();
    expect(disposed, isFalse);
    held.release();
    await disposing.timeout(const Duration(seconds: 2));
    expect(harness.duplex.server.closeCode, SessionCloseCode.goingAway);
  });

  test('OT-SES-225 no timer is left armed when the peer closes the session '
      '(issue 91)', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    expect(harness.time.pendingTimers, greaterThan(0));

    await harness.duplex.client.close(SessionCloseCode.done);
    await harness.duplex.server.whenClosed.timeout(const Duration(seconds: 2));
    await pump();
    expect(harness.time.pendingTimers, 0);
  });

  test('OT-SES-225 revoke closes auth-expired at once', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    await harness.server.revoke();
    await harness.waitClosed(SessionCloseCode.authExpired);
  });

  test(
    'OT-SES-201 control-stream end after ready is protocol-violation',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      await harness.duplex.client.control.finish();
      await harness.waitClosed(SessionCloseCode.protocolViolation);
    },
  );

  test('OT-SES-104 unknown control type byte closes the session', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    await harness.duplex.client.control.write(Uint8List.fromList([0x07, 0x00]));
    await harness.waitClosed(SessionCloseCode.protocolViolation);
  });

  test('OT-SES-230 DRAIN refuses new streams then closes going-away', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.handler.holds['v1/items/watch/{id}'] = Completer<void>();
    final watch = await harness.openOperation('v1/items/watch/{id}', [
      OpenParameter('id', UuidSlotValue(itemId)),
    ]);
    await harness.handler.entered.future.timeout(const Duration(seconds: 2));
    final drain = harness.server.drain();
    final drainFrame = await harness.readControl();
    expect(drainFrame?.type, FrameType.drain);
    final late = await harness.openGet();
    await harness.waitPeerReset(late, StreamResetCode.refused);
    harness.handler.holds['v1/items/watch/{id}']!.complete();
    final message = await harness.readStream(watch);
    expect(message?.type, FrameType.message);
    await drain.timeout(const Duration(seconds: 2));
    await harness.waitClosed(SessionCloseCode.goingAway);
  });

  test('OT-SES-221 authenticate-zero-lifetime is 401', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello();
    await harness.writeAuthenticate('member-zero-lifetime');
    await harness.readControl();
    final problem = await harness.readControl();
    expect(harness.readProblem(problem!).title, 'unauthenticated');
    await harness.waitClosed(SessionCloseCode.unauthenticated);
  });

  test('OT-SES-224 authenticate-expired-in-tolerance is 401', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.writeHello();
    await harness.writeAuthenticate('member-expired-in-tolerance');
    await harness.readControl();
    final problem = await harness.readControl();
    expect(harness.readProblem(problem!).status, 401);
    await harness.waitClosed(SessionCloseCode.unauthenticated);
  });
}

/// A server session whose control stream counts the reads that have not completed.
final class _ReadCountingSession implements DuplexSession {
  _ReadCountingSession(this._inner, {void Function(int index)? beforeWrite})
    : _control = _ReadCountingStream(_inner.control, beforeWrite);

  final DuplexSession _inner;
  final _ReadCountingStream _control;

  /// The most control reads that were pending at once.
  int get mostPendingReads => _control.most;

  @override
  SessionTransportKind get transport => _inner.transport;

  @override
  SessionCodecKind get codec => _inner.codec;

  @override
  DuplexStream get control => _control;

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

final class _ReadCountingStream implements DuplexStream {
  _ReadCountingStream(this._inner, this._beforeWrite);

  final DuplexStream _inner;
  final void Function(int index)? _beforeWrite;
  int _writes = 0;
  int _pending = 0;
  int most = 0;

  @override
  Future<Uint8List?> read() async {
    _pending++;
    if (_pending > most) {
      most = _pending;
    }
    try {
      return await _inner.read();
    } finally {
      _pending--;
    }
  }

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    _beforeWrite?.call(_writes++);
    return _inner.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  void cancelRead() => _inner.cancelRead();

  @override
  Future<void> finish() => _inner.finish();

  @override
  Future<void> reset(StreamResetCode code) => _inner.reset(code);

  @override
  StreamResetCode? get peerReset => _inner.peerReset;
}
