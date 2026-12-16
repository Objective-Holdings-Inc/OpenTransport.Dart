// The floor of the automatic refresh (OT-SES-265, issue 120) and the bounds of `expiresIn` (OT-SES-111) as a client reads
// them, against a server that this test plays by hand: the scenarios of `refresh.json` and `session.json` whose subject
// is the client.
@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/fake_clock.dart';
import 'support/harness.dart';

void main() {
  group('OT-SES-265 the floor of the automatic refresh', () {
    test('client-refresh-floor-after-a-short-lifetime: a lifetime of one second is refreshed ten seconds after the previous REFRESH, not after half a second', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake();
      await peer.advance(const Duration(milliseconds: 149000));
      await peer.advance(const Duration(milliseconds: 1000));
      expect((await peer.readFrame()).type, FrameType.refresh);
      final lifetimes = <Duration>[];
      peer.client.onAuthenticationRefreshed(lifetimes.add);
      await peer.writeRefreshed(1000000);
      await peer.settle();
      expect(lifetimes, [const Duration(seconds: 1)]);
      final asked = peer.tokensAsked;
      final next = peer.watchFrame();
      await peer.advance(const Duration(milliseconds: 9999));
      expect(next.arrived, isFalse, reason: 'nothing is sent at 9,999 ms');
      expect(peer.tokensAsked, asked, reason: 'the provider is not asked yet');
      await peer.advance(const Duration(milliseconds: 1));
      expect(peer.tokensAsked, asked + 1, reason: 'asked at 10,000 ms');
      expect((await next.frame).type, FrameType.refresh);
      await peer.writeRefreshed(300000000);
      await peer.settle();
      expect(lifetimes.last, const Duration(seconds: 300));
    });

    test('client-refresh-floor-after-a-short-first-lifetime: the first REFRESH of a lifetime of one second comes ten seconds after AUTHENTICATED was read', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 1000000);
      final asked = peer.tokensAsked;
      final next = peer.watchFrame();
      await peer.advance(const Duration(milliseconds: 9999));
      expect(next.arrived, isFalse, reason: 'nothing is sent at 9,999 ms');
      expect(peer.tokensAsked, asked, reason: 'the provider is not asked yet');
      await peer.advance(const Duration(milliseconds: 1));
      expect(peer.tokensAsked, asked + 1, reason: 'asked at 10,000 ms');
      expect((await next.frame).type, FrameType.refresh);
      await peer.writeRefreshed(300000000);
      await peer.settle();
      expect(peer.client.lifetime, const Duration(seconds: 300));
    });

    test('client-refresh-backoff-after-a-refusal-is-not-the-floor: after a refusal the backoff of five seconds applies, not the floor', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      await peer.advance(const Duration(milliseconds: 149000));
      await peer.advance(const Duration(milliseconds: 1000));
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeRefreshed(1000000);
      await peer.settle();
      final second = peer.watchFrame();
      final askedBefore = peer.tokensAsked;
      await peer.advance(const Duration(milliseconds: 9999));
      expect(second.arrived, isFalse);
      expect(peer.tokensAsked, askedBefore);
      await peer.advance(const Duration(milliseconds: 1));
      expect((await second.frame).type, FrameType.refresh);
      await peer.writeProblem(ProblemCodes.unauthenticated);
      await peer.settle();
      expect(failed.single?.title, 'unauthenticated');
      final third = peer.watchFrame();
      final askedAfterRefusal = peer.tokensAsked;
      await peer.advance(const Duration(milliseconds: 4999));
      expect(third.arrived, isFalse, reason: 'nothing is sent at 4,999 ms');
      expect(peer.tokensAsked, askedAfterRefusal);
      await peer.advance(const Duration(milliseconds: 1));
      expect(
        peer.tokensAsked,
        askedAfterRefusal + 1,
        reason: 'the backoff, not the floor',
      );
      expect((await third.frame).type, FrameType.refresh);
      await peer.writeRefreshed(300000000);
      await peer.settle();
      expect(peer.client.lifetime, const Duration(seconds: 300));
    });

    test('a REFRESH of the application counts as the previous REFRESH: the automatic one is held ten seconds after it', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 30000000);
      // The schedule of 30 s is 15 s; the application refreshes at 12 s, and the answer has a lifetime of one second.
      await peer.advance(const Duration(seconds: 12));
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeRefreshed(1000000);
      expect(await refresh, const Duration(seconds: 1));
      final next = peer.watchFrame();
      await peer.advance(const Duration(milliseconds: 9999));
      expect(
        next.arrived,
        isFalse,
        reason: 'ten seconds after the REFRESH at 12 s are 22 s',
      );
      await peer.advance(const Duration(milliseconds: 1));
      expect((await next.frame).type, FrameType.refresh);
    });

    test('an automatic refresh that is due while the application\'s own REFRESH is in flight is not owed after its answer: the answer set the next moment, and nothing is sent before it', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 30000000);
      // The schedule of 30 s is due at 15 s. The application refreshes at 14.99 s and its provider is slow: the timer of the
      // schedule fires while that refresh holds the gate.
      await peer.advance(const Duration(milliseconds: 14990));
      final tokens = Completer<void>();
      peer.holdTokens = tokens;
      final refresh = peer.client.refreshAuthentication();
      await peer.settle();
      await peer.advance(const Duration(milliseconds: 10));
      tokens.complete();
      expect((await peer.readFrame()).type, FrameType.refresh);
      peer.holdTokens = null;
      await peer.writeRefreshed(300000000);
      expect(await refresh, const Duration(seconds: 300));
      await peer.settle();
      final asked = peer.tokensAsked;
      // The floor of ten seconds and then the schedule of the new lifetime (150 s): no REFRESH before it.
      await peer.advance(const Duration(milliseconds: 9999));
      await peer.advance(const Duration(milliseconds: 1));
      await peer.advance(const Duration(milliseconds: 139999));
      expect(peer.tokensAsked, asked, reason: 'nothing before 150 s');
      await peer.advance(const Duration(milliseconds: 1));
      expect(peer.tokensAsked, asked + 1, reason: 'the schedule of 150 s');
    });

    test('a refresh that waited for the floor is not sent after a REFRESH of the application answered with subject-changed: the schedule ends there (OT-SES-263)', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 5000000);
      // The schedule of 5 s is due at 2.5 s, behind the floor of 10 s that AUTHENTICATED holds.
      await peer.advance(const Duration(milliseconds: 2500));
      final asked = peer.tokensAsked;
      // The application refreshes at 3 s, and the server answers subject-changed.
      await peer.advance(const Duration(milliseconds: 500));
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeProblem(ProblemCodes.subjectChanged);
      await expectLater(refresh, throwsA(isA<AuthenticationRefreshFailed>()));
      final askedAfter = peer.tokensAsked;
      expect(askedAfter, asked + 1);
      expect(
        peer.time.pendingTimers,
        0,
        reason: 'subject-changed releases the floor timer',
      );
      // The floor of the application's REFRESH ends at 13 s, and a day later: no automatic REFRESH.
      await peer.advance(const Duration(seconds: 11));
      await peer.advance(const Duration(hours: 24));
      expect(peer.tokensAsked, askedAfter);
    });

    test('a token that the writer refuses is a failure of the provider: reported once, counted, and tried again after the backoff of five seconds (OT-SES-263), not a schedule that is lost', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake();
      peer.unsendableTokenAt = 1;
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      await peer.advance(const Duration(seconds: 150));
      expect(failed.map((p) => p?.title), ['token-provider-failed']);
      final next = peer.watchFrame();
      final asked = peer.tokensAsked;
      await peer.advance(const Duration(milliseconds: 4999));
      expect(peer.tokensAsked, asked);
      await peer.advance(const Duration(milliseconds: 1));
      expect(peer.tokensAsked, asked + 1);
      expect((await next.frame).type, FrameType.refresh);
      expect(peer.client.closeCode, isNull);
    });

    test('an answer that comes after more than the floor: the automatic refresh goes by the schedule of the new lifetime, not at once or twice', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 5000000);
      await peer.advance(const Duration(seconds: 12));
      final asked = peer.tokensAsked;
      expect((await peer.readFrame()).type, FrameType.refresh);
      expect(asked, 2, reason: 'the first automatic REFRESH went at 10 s');
      // The answer is read 2 s after the floor ended, with a lifetime of 100 s: the next one is at 50 s.
      await peer.writeRefreshed(100000000);
      await peer.settle();
      await peer.advance(const Duration(milliseconds: 49999));
      expect(peer.tokensAsked, asked);
      await peer.advance(const Duration(milliseconds: 1));
      expect(peer.tokensAsked, asked + 1);
    });

    test('a peer-initiated close cancels both the refresh timer and the floor timer', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 5000000);
      expect(peer.time.pendingTimers, 2);
      await peer.duplex.server.close(SessionCloseCode.goingAway);
      await peer.settle();
      expect(
        peer.time.pendingTimers,
        0,
        reason: 'closing the session releases both refresh and floor timers',
      );
    });

    test('a stale floor timer callback from an earlier generation is ignored after a new REFRESH holds the floor', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 5000000);
      // Auto-refresh comes due at 2.5 s and waits behind the 10 s floor (generation 1).
      await peer.advance(const Duration(milliseconds: 2500));
      // Collect generation 1's floor timer at 10 s without invoking it yet.
      peer.time.advance(const Duration(milliseconds: 7500), invoke: false);
      // The application refreshes at 10 s, arming a new 10 s floor (generation 2, until 20 s).
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeRefreshed(1000000);
      expect(await refresh, const Duration(seconds: 1));
      await peer.settle();
      // Now invoke the stale generation 1 callback: it must not clear generation 2's floor.
      peer.time.invokeQueued();
      await peer.settle();
      final asked = peer.tokensAsked;
      final next = peer.watchFrame();
      await peer.advance(const Duration(milliseconds: 9999));
      expect(
        next.arrived,
        isFalse,
        reason: 'generation 2 floor still holds until 20 s',
      );
      expect(peer.tokensAsked, asked);
      await peer.advance(const Duration(milliseconds: 1));
      expect(peer.tokensAsked, asked + 1);
      expect((await next.frame).type, FrameType.refresh);
    });

    test('a token longer than 8,192 UTF-8 bytes fails an automatic refresh as 503 token-provider-failed without writing REFRESH (OT-SES-263)', () async {
      for (final oversized in [
        'a' * (SessionLimits.tokenUtf8Bytes + 1),
        '\u00e9' * (SessionLimits.tokenUtf8Bytes ~/ 2 + 1),
      ]) {
        final peer = _Peer();
        addTearDown(peer.dispose);
        await peer.handshake();
        peer.customTokens[1] = oversized;
        final failed = <Problem?>[];
        peer.client.onAuthenticationRefreshFailed(failed.add);
        final next = peer.watchFrame();
        await peer.advance(const Duration(seconds: 150));
        expect(next.arrived, isFalse, reason: 'no REFRESH frame is written');
        expect(failed, hasLength(1));
        expect(failed.single?.status, 503);
        expect(failed.single?.title, 'token-provider-failed');
        expect(peer.client.closeCode, isNull);
        final asked = peer.tokensAsked;
        await peer.advance(const Duration(milliseconds: 4999));
        expect(peer.tokensAsked, asked);
        await peer.advance(const Duration(milliseconds: 1));
        expect(peer.tokensAsked, asked + 1);
        expect((await next.frame).type, FrameType.refresh);
      }
    });

    test('a manual refresh with a token longer than 8,192 bytes throws StateError without including token bytes', () async {
      final peer = _Peer(autoRefresh: false);
      addTearDown(peer.dispose);
      await peer.handshake();
      const secretMarker = 'SENTINEL-SECRET-TOKEN-MARKER';
      peer.customTokens[1] =
          secretMarker + ('x' * SessionLimits.tokenUtf8Bytes);
      await expectLater(
        peer.client.refreshAuthentication(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            isNot(contains(secretMarker)),
          ),
        ),
      );
      expect(peer.client.closeCode, isNull);
    });

    test('JSON-escaped tokens that expand past controlPayload fail automatic refresh as 503 token-provider-failed without writing REFRESH', () async {
      for (final expanded in [
        '\x00' * 2729,
        '"' * SessionLimits.tokenUtf8Bytes,
      ]) {
        final peer = _Peer(codec: SessionCodecKind.json);
        addTearDown(peer.dispose);
        await peer.handshake();
        peer.customTokens[1] = expanded;
        final failed = <Problem?>[];
        peer.client.onAuthenticationRefreshFailed(failed.add);
        var rawArrived = false;
        peer.duplex.server.control.read().then((bytes) {
          if (bytes != null) {
            rawArrived = true;
          }
        }).ignore();
        await peer.advance(const Duration(seconds: 150));
        expect(rawArrived, isFalse, reason: 'no REFRESH bytes are written');
        expect(failed, hasLength(1));
        expect(failed.single?.status, 503);
        expect(failed.single?.title, 'token-provider-failed');
        expect(peer.client.closeCode, isNull);
      }
    });

    test('handshake rejects empty, oversized, and JSON-expanded initial tokens without writing AUTHENTICATE or leaking token bytes', () async {
      const marker = 'HANDSHAKE-SECRET-MARKER';
      final cases = <(SessionCodecKind, String)>[
        (SessionCodecKind.messagePack, ''),
        (
          SessionCodecKind.messagePack,
          marker + ('a' * SessionLimits.tokenUtf8Bytes),
        ),
        (SessionCodecKind.json, '\x00' * 2729),
        (SessionCodecKind.json, '"' * SessionLimits.tokenUtf8Bytes),
      ];
      for (final (codec, badToken) in cases) {
        final peer = _Peer(codec: codec, autoRefresh: false);
        addTearDown(peer.dispose);
        peer.customTokens[0] = badToken;
        final handshake = peer.client.handshake();
        final hello = await peer.readFrame();
        expect(hello.type, FrameType.hello);
        var rawArrived = false;
        peer.duplex.server.control.read().then((bytes) {
          if (bytes != null) {
            rawArrived = true;
          }
        }).ignore();
        await expectLater(
          handshake,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              isNot(contains(marker)),
            ),
          ),
        );
        await peer.settle();
        expect(
          rawArrived,
          isFalse,
          reason: 'no AUTHENTICATE bytes are written',
        );
      }
    });
  });

  group('OT-SES-111 expiresIn is greater than zero and at most 24 hours', () {
    test('authenticated-expires-in-at-the-ceiling-is-read: exactly 86,400,000,000 microseconds is read and the session is ready', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(
        expiresIn: SessionLimits.expiresInCeilingMicroseconds,
      );
      expect(peer.client.closeCode, isNull);
      expect(peer.client.lifetime, const Duration(hours: 24));
    });

    test('authenticated-expires-in-above-the-ceiling-closes: one microsecond above refuses the frame and closes protocol-violation', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(
        expiresIn: SessionLimits.expiresInCeilingMicroseconds + 1,
      );
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
    });

    test('authenticated-expires-in-zero-closes: a lifetime of zero refuses the frame and closes protocol-violation', () async {
      final peer = _Peer();
      addTearDown(peer.dispose);
      await peer.handshake(expiresIn: 0);
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
    });

    test('client-refreshed-at-the-ceiling-is-read: a REFRESHED at exactly 86,400,000,000 microseconds is accepted', () async {
      final peer = _Peer(autoRefresh: false);
      addTearDown(peer.dispose);
      await peer.handshake();
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeRefreshed(SessionLimits.expiresInCeilingMicroseconds);
      expect(await refresh, const Duration(hours: 24));
      expect(peer.client.closeCode, isNull);
      expect(peer.client.lifetime, const Duration(hours: 24));
    });

    test('client-refreshed-above-the-ceiling-closes: a REFRESHED above the ceiling closes protocol-violation', () async {
      final peer = _Peer(autoRefresh: false);
      addTearDown(peer.dispose);
      await peer.handshake();
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeRefreshed(SessionLimits.expiresInCeilingMicroseconds + 1);
      await expectLater(refresh, throwsA(isA<SessionCancelled>()));
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
    });
  });
}

/// A server that this test plays by hand: it answers the handshake with the lifetime the test gives, and then says what the
/// test makes it say.
final class _Peer {
  _Peer({
    bool autoRefresh = true,
    SessionCodecKind codec = SessionCodecKind.messagePack,
  }) : time = FakeSessionClock(harnessStart),
       duplex = MemoryDuplexPair(codec: codec) {
    client = SessionClient(
      transport: duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: time,
        enableAutoRefresh: autoRefresh,
      ),
      tokens: (_) async {
        final index = tokensAsked++;
        if (index == unsendableTokenAt) {
          return unsendableToken;
        }
        final custom = customTokens[index];
        if (custom != null) {
          return custom;
        }
        final hold = holdTokens;
        if (hold != null && index > 0) {
          await hold.future;
        }
        return 'token-$index';
      },
    );
  }

  final FakeSessionClock time;
  final MemoryDuplexPair duplex;
  late final SessionClient client;
  int tokensAsked = 0;

  /// When set, the token provider waits for it (not for the first token).
  Completer<void>? holdTokens;

  /// The index of the token that the provider gives and that no writer can send (a text with an unpaired surrogate).
  int? unsendableTokenAt;
  final Map<int, String> customTokens = {};
  static const String unsendableToken = '\uD800';

  Future<void> handshake({int expiresIn = 300000000}) async {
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
          Authenticated(expiresIn),
          take,
        ),
      ),
    );
    await settle();
  }

  Future<void> writeRefreshed(int expiresIn) => duplex.server.control.write(
    FrameBytes.encodePayload(
      FrameType.refreshed,
      duplex.server.codec,
      (take) => ProtocolCodec.writeRefreshed(
        duplex.server.codec,
        Refreshed(expiresIn),
        take,
      ),
    ),
  );

  Future<void> writeProblem(Problem problem) => duplex.server.control.write(
    FrameBytes.encodePayload(
      FrameType.problem,
      duplex.server.codec,
      (take) => ProtocolCodec.writeProblem(duplex.server.codec, problem, take),
    ),
  );

  Future<SessionFrame> readFrame() async {
    final raw = await duplex.server.control.read();
    return FrameCodec.tryRead(
      raw!,
      duplex.server.transport,
      SessionLimits.messagePayload,
    ).frame!;
  }

  /// Starts to read the next frame of the client and says whether it has arrived: a test that asserts that nothing was sent
  /// keeps the read, so a frame that comes later is not lost.
  _Watch watchFrame() => _Watch(readFrame());

  Future<void> advance(Duration by) async {
    time.advance(by);
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await pump();
    }
  }

  Future<void> dispose() => client.dispose();
}

final class _Watch {
  _Watch(this.frame) {
    frame.then((_) => arrived = true).ignore();
  }

  final Future<SessionFrame> frame;
  bool arrived = false;
}
