@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/failable_session.dart';
import 'support/fake_clock.dart';
import 'support/fixture_validator.dart';
import 'support/forwarding_session.dart';
import 'support/harness.dart';

/// OT-SES-263 (a token provider that fails), OT-SES-264 (a client that loses its transport) and OT-SES-412 (the local
/// problems and the reserved `type` values).
void main() {
  _tokenProviderFails();
  _reservedTypesAreRefused();
  _lostConnection();
  _closeThatFails();
  _securityReview();
  _reviewRound();
}

const _typePrefix = 'https://opentransport.dev/problems/';

Future<void> _settle() async {
  for (var i = 0; i < 8; i++) {
    await pump();
  }
}

Future<void> _advance(SessionHarness harness, int milliseconds) async {
  harness.time.advance(Duration(milliseconds: milliseconds));
  await _settle();
}

void _expectLocal(Problem? problem, String code) {
  expect(problem, isNotNull);
  expect(problem!.status, 503);
  expect(problem.title, code);
  expect(problem.type, '$_typePrefix$code');
  expect(problem.detail, isNull);
  expect(problem.errors, isEmpty);
}

void _tokenProviderFails() {
  group('OT-SES-263 a token provider that fails', () {
    test('no REFRESH is written, each failed attempt is reported once as token-provider-failed, and the next attempt waits 5 s, 10 s, then 20 s', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      var asked = 0;
      final session = FailableControlSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async {
          asked++;
          if (asked == 1) {
            return 'member';
          }
          if (asked <= 4) {
            throw StateError('the provider failed');
          }
          return 'member-renewed';
        },
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      final refreshed = <Duration>[];
      client
        ..onAuthenticationRefreshFailed(failed.add)
        ..onAuthenticationRefreshed(refreshed.add);
      await client.handshake();
      await _advance(harness, 149999);
      expect(asked, 1);
      await _advance(harness, 1);
      expect(asked, 2);
      expect(failed, hasLength(1));
      _expectLocal(failed.single, 'token-provider-failed');
      await _advance(harness, 4999);
      expect(asked, 2);
      await _advance(harness, 1);
      expect(asked, 3);
      expect(failed, hasLength(2));
      await _advance(harness, 9999);
      expect(asked, 3);
      await _advance(harness, 1);
      expect(asked, 4);
      expect(failed, hasLength(3));
      for (final problem in failed) {
        _expectLocal(problem, 'token-provider-failed');
      }
      expect(
        session.control.written,
        isNot(contains(FrameType.refresh.wire)),
        reason: 'a failed provider sends no frame',
      );
      await _advance(harness, 19999);
      expect(asked, 4);
      expect(refreshed, isEmpty);
      await _advance(harness, 1);
      expect(asked, 5);
      expect(refreshed, [const Duration(seconds: 300)]);
      expect(
        failed,
        hasLength(3),
        reason: 'the refresh that worked is no failure',
      );
      expect(session.control.written, contains(FrameType.refresh.wire));
      expect(client.closeCode, isNull, reason: 'the session goes on');
    });

    test(
      'a provider that returns no token (an empty text) fails the attempt',
      () async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        var asked = 0;
        final client = SessionClient(
          transport: harness.duplex.client,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
          ),
          tokens: (_) async {
            asked++;
            return asked == 1 ? 'member' : '';
          },
        );
        addTearDown(client.dispose);
        final failed = <Problem?>[];
        client.onAuthenticationRefreshFailed(failed.add);
        await client.handshake();
        await _advance(harness, 150000);
        expect(failed, hasLength(1));
        _expectLocal(failed.single, 'token-provider-failed');
        expect(client.closeCode, isNull);
      },
    );

    test('a provider that gives the token of the last REFRESH again is a failed attempt, and the client tries again', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      var asked = 0;
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async {
          asked++;
          // The handshake token again, even when asked for a new one.
          return asked <= 3 ? 'member' : 'member-renewed';
        },
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      final refreshed = <Duration>[];
      client
        ..onAuthenticationRefreshFailed(failed.add)
        ..onAuthenticationRefreshed(refreshed.add);
      await client.handshake();
      await _advance(harness, 150000);
      expect(failed, hasLength(1));
      _expectLocal(failed.single, 'token-provider-failed');
      expect(refreshed, isEmpty);
      await _advance(harness, 5000);
      expect(refreshed, [const Duration(seconds: 300)]);
    });

    test('a refusal of the server and a failure of the provider count together on one schedule, and a refresh that works resets it', () async {
      final harness = SessionHarness.startReady(validator: _RefuseOnce());
      addTearDown(harness.dispose);
      var asked = 0;
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async {
          asked++;
          if (asked == 1) {
            return 'member';
          }
          if (asked == 3 || asked == 5) {
            throw StateError('the provider failed');
          }
          return 'member-renewed-$asked';
        },
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      final refreshed = <Duration>[];
      client
        ..onAuthenticationRefreshFailed(failed.add)
        ..onAuthenticationRefreshed(refreshed.add);
      await client.handshake();
      // Attempt 1 (token 2): the server refuses it.
      await _advance(harness, 150000);
      expect(failed.map((p) => p?.title), ['unauthenticated']);
      // 5 s later attempt 2 (token 3) fails in the provider: the second failure of the series.
      await _advance(harness, 5000);
      expect(asked, 3);
      expect(failed.map((p) => p?.title), [
        'unauthenticated',
        'token-provider-failed',
      ]);
      // The next one is after 10 s, not 5.
      await _advance(harness, 9999);
      expect(asked, 3);
      await _advance(harness, 1);
      expect(asked, 4);
      expect(refreshed, hasLength(1));
      // The refresh that worked reset the schedule: the next failure waits 5 s.
      await _advance(harness, 150000);
      expect(asked, 5);
      expect(failed.map((p) => p?.title).last, 'token-provider-failed');
      await _advance(harness, 4999);
      expect(asked, 5);
      await _advance(harness, 1);
      expect(asked, 6);
      expect(refreshed, hasLength(2));
    });

    test(
      'the delay after the fifth failed attempt is 60 s, and stays 60 s',
      () async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        var asked = 0;
        final client = SessionClient(
          transport: harness.duplex.client,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
          ),
          tokens: (_) async {
            asked++;
            if (asked == 1) {
              // No `exp`: the session lasts the longest credential lifetime, so the series is not cut by the expiry.
              return 'member-no-expiry';
            }
            throw StateError('the provider failed');
          },
        );
        addTearDown(client.dispose);
        final failed = <Problem?>[];
        client.onAuthenticationRefreshFailed(failed.add);
        await client.handshake();
        await _advance(
          harness,
          RefreshSchedule.delay(
            client.lifetime!,
            const Duration(
              minutes: SessionLimits.refreshBeforeExpirationMinutes,
            ),
          ).inMilliseconds,
        );
        expect(asked, 2);
        for (final wait in [5000, 10000, 20000, 40000, 60000, 60000, 60000]) {
          final before = asked;
          await _advance(harness, wait - 1);
          expect(asked, before, reason: 'before $wait ms');
          await _advance(harness, 1);
          expect(asked, before + 1, reason: 'at $wait ms');
        }
        expect(failed, hasLength(8));
        expect(client.closeCode, isNull);
      },
    );

    test('a refresh that the application asks for fails with the exception of the provider, with no report and no schedule', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      var asked = 0;
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async {
          asked++;
          if (asked == 1) {
            return 'member';
          }
          throw StateError('the provider failed');
        },
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      client.onAuthenticationRefreshFailed(failed.add);
      await client.handshake();
      await expectLater(
        client.refreshAuthentication(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'the provider failed',
          ),
        ),
      );
      expect(failed, isEmpty);
      await _advance(harness, 3600000);
      expect(
        asked,
        2,
        reason:
            'a client without automatic refresh makes no attempt of its own',
      );
    });
  });
}

void _reservedTypesAreRefused() {
  group('OT-SES-412 the two reserved types', () {
    for (final codec in SessionCodecKind.values) {
      test(
        'a PROBLEM whose type is reserved is refused as a status outside OT-SES-401 (range), whatever its status, title and members, on ${codec.name}',
        () {
          for (final code in ['token-provider-failed', 'connection-lost']) {
            for (final problem in [
              ProblemCodes.create(503, code),
              Problem(
                status: 500,
                title: 'anything',
                type: '$_typePrefix$code',
              ),
              Problem(
                status: 400,
                title: code,
                type: '$_typePrefix$code',
                detail: 'x',
                errors: const [ProblemError(message: 'm', path: '')],
              ),
            ]) {
              final read = ProtocolCodec.readProblem(
                codec,
                _problemPayload(codec, problem),
              );
              expect(read.reason, WireReason.range, reason: problem.type);
              expect(read.value, isNull);
            }
          }
        },
      );

      test(
        'another case, a fragment, a query, a trailing path or another prefix is another type, byte for byte, on ${codec.name}',
        () {
          for (final type in [
            '${_typePrefix}Connection-Lost',
            '${_typePrefix}connection-lost/',
            '${_typePrefix}connection-lost#x',
            '${_typePrefix}connection-lost?x',
            '${_typePrefix}token-provider-failed2',
            'http://opentransport.dev/problems/connection-lost',
            'about:blank',
          ]) {
            final read = ProtocolCodec.readProblem(
              codec,
              _problemPayload(
                codec,
                Problem(status: 503, title: 'unavailable', type: type),
              ),
            );
            expect(read.reason, WireReason.none, reason: type);
            expect(read.value?.type, type);
          }
        },
      );
    }

    test('a refresh answered with a reserved type: the session closes protocol-violation, and the refresh fails with the closed session', () async {
      final peer = _ScriptedPeer(autoRefresh: false);
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeProblem(ProblemCodes.create(503, 'connection-lost'));
      await expectLater(refresh, throwsA(isA<SessionCancelled>()));
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
      expect(
        failed,
        isEmpty,
        reason: 'the application asked: it gets the failure of its call',
      );
    });

    test('an automatic refresh answered with a reserved type: the session closes protocol-violation, one report with the closed session and no problem, and no schedule', () async {
      final peer = _ScriptedPeer(autoRefresh: true);
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      final seenClose = <SessionCloseCode?>[];
      peer.client.onAuthenticationRefreshFailed((problem) {
        failed.add(problem);
        seenClose.add(peer.client.closeCode);
      });
      peer.time.advance(const Duration(seconds: 150));
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeProblem(
        ProblemCodes.create(503, 'token-provider-failed'),
      );
      await _settle();
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
      expect(failed, [
        isNull,
      ], reason: 'once, with the closed session and no problem');
      expect(seenClose, [
        SessionCloseCode.protocolViolation,
      ], reason: 'the close has started when the listener runs');
      final asked = peer.tokensAsked;
      peer.time.advance(const Duration(minutes: 10));
      await _settle();
      expect(
        peer.tokensAsked,
        asked,
        reason: 'the schedule ends with the session',
      );
      expect(failed, hasLength(1));
    });

    test('a PROBLEM of another type that answers a refresh is still reported with its problem, and the session goes on', () async {
      final peer = _ScriptedPeer(autoRefresh: false);
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeProblem(
        const Problem(
          status: 503,
          title: 'unavailable',
          type: '${_typePrefix}connection-lost/',
        ),
      );
      await expectLater(refresh, throwsA(isA<AuthenticationRefreshFailed>()));
      expect(failed.single?.title, 'unavailable');
      expect(peer.client.closeCode, isNull);
    });
  });
}

void _lostConnection() {
  group('OT-SES-264 a client that loses its transport', () {
    test('the in-memory session can lose its connection: no close code is written, it reports going-away, and the peer sees the end', () async {
      final pair = MemoryDuplexPair();
      expect(pair.client, isA<LostConnection>());
      (pair.client as LostConnection).loseConnection();
      expect(pair.client.closeCode, SessionCloseCode.goingAway);
      await pair.client.whenClosed;
      await pair.server.whenClosed;
      expect(pair.server.closeCode, SessionCloseCode.goingAway);
      expect(await pair.client.control.read(), isNull);
    });

    test('the control stream is lost: the connection is lost (no close code), the session reports going-away, a call opened afterwards fails at once and writes nothing, and so does a refresh', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await client.handshake();
      final writes = session.control.written.length;
      session.control.failRead(StateError('the transport failed'));
      await _settle();
      expect(session.loseConnectionCalls, 1);
      expect(session.closeCalls, 0, reason: 'no session close code is written');
      expect(client.closeCode, SessionCloseCode.goingAway);
      expect(session.closeCode, SessionCloseCode.goingAway);
      await session.whenClosed;
      await expectLater(
        client.openCall(const Open('v1/items/get/{id}', [])),
        throwsA(isA<SessionCancelled>()),
      );
      expect(session.openStreamCalls, 0, reason: 'it opens no stream');
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
      expect(
        session.control.written.length,
        writes,
        reason: 'and writes nothing',
      );
      await expectLater(
        client.openClientChannel('v1/items/client', const {}),
        throwsA(isA<SessionCancelled>()),
      );
      expect(session.openStreamCalls, 0);
    });

    test('a REFRESH whose write fails ends the session as a lost connection: the refresh fails with the closed session, it is not the error of the write', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      var asked = 0;
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => asked++ == 0 ? 'member' : 'member-renewed',
      );
      addTearDown(client.dispose);
      await client.handshake();
      session.control.failWrites(StateError('the write failed'));
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
      expect(session.loseConnectionCalls, 1);
      expect(session.closeCalls, 0);
      expect(client.closeCode, SessionCloseCode.goingAway);
      await expectLater(
        client.openCall(const Open('v1/items/get/{id}', [])),
        throwsA(isA<SessionCancelled>()),
      );
      expect(session.openStreamCalls, 0);
    });

    test('an automatic refresh whose write fails reports the failed refresh once, with connection-lost, and then the session is closed going-away', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      var asked = 0;
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async => asked++ == 0 ? 'member' : 'member-renewed',
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      client.onAuthenticationRefreshFailed(failed.add);
      await client.handshake();
      session.control.failWrites(StateError('the write failed'));
      await _advance(harness, 150000);
      expect(failed, hasLength(1));
      _expectLocal(failed.single, 'connection-lost');
      expect(client.closeCode, SessionCloseCode.goingAway);
      expect(session.loseConnectionCalls, 1);
      expect(session.closeCalls, 0);
      await _advance(harness, 600000);
      expect(failed, hasLength(1), reason: 'no schedule is left');
      expect(asked, 2);
    });

    test('a transport that is no LostConnection is ended by the client without a close code, and the client reports going-away', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = FailableControlSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await client.handshake();
      session.control.failRead(StateError('the transport failed'));
      await _settle();
      expect(session.closeCalls, 0, reason: 'no session close code is written');
      expect(session.cancelPendingCalls, greaterThan(0));
      expect(client.closeCode, SessionCloseCode.goingAway);
      await expectLater(
        client.openCall(const Open('v1/items/get/{id}', [])),
        throwsA(isA<SessionCancelled>()),
      );
      expect(session.openStreamCalls, 0);
    });

    test('a write of the handshake that fails ends the session as a lost connection too', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      session.control.failWrites(StateError('the write failed'));
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await expectLater(client.handshake(), throwsA(isA<SessionCancelled>()));
      expect(session.loseConnectionCalls, 1);
      expect(session.closeCalls, 0);
      expect(client.closeCode, SessionCloseCode.goingAway);
    });

    test('a FIN that the server sent on the control stream is no lost connection: it is a protocol violation (OT-SES-201)', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await client.handshake();
      await harness.duplex.server.control.finish();
      await _settle();
      expect(session.loseConnectionCalls, 0);
      expect(client.closeCode, SessionCloseCode.protocolViolation);
    });
  });
}

Uint8List _problemPayload(SessionCodecKind codec, Problem problem) {
  final frame = FrameBytes.encodePayload(
    FrameType.problem,
    codec,
    (take) => ProtocolCodec.writeProblem(codec, problem, take),
  );
  return FrameCodec.tryRead(
    frame,
    SessionTransportKind.webTransport,
    SessionLimits.messagePayload,
  ).frame!.payload;
}

/// A server that this test plays by hand: it answers the handshake and then says what the test makes it say.
final class _ScriptedPeer {
  _ScriptedPeer({
    required bool autoRefresh,
    DuplexSession Function(DuplexSession client)? wrap,
  }) : time = FakeSessionClock(harnessStart),
       duplex = MemoryDuplexPair() {
    client = SessionClient(
      transport: wrap == null ? duplex.client : wrap(duplex.client),
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: time,
        enableAutoRefresh: autoRefresh,
      ),
      tokens: (_) async => 'token-${tokensAsked++}',
    );
  }

  final FakeSessionClock time;
  final MemoryDuplexPair duplex;
  late final SessionClient client;
  int tokensAsked = 0;

  Future<void> handshake() async {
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
    await _settle();
  }

  Future<SessionFrame> readFrame() async {
    final raw = await duplex.server.control.read();
    return FrameCodec.tryRead(
      raw!,
      duplex.server.transport,
      SessionLimits.messagePayload,
    ).frame!;
  }

  Future<void> writeProblem(Problem problem) => duplex.server.control.write(
    FrameBytes.encodePayload(
      FrameType.problem,
      duplex.server.codec,
      (take) => ProtocolCodec.writeProblem(duplex.server.codec, problem, take),
    ),
  );

  Future<void> dispose() => client.dispose();
}

/// Refuses the first `REFRESH` token it is asked about, accepts every other.
final class _RefuseOnce implements CredentialValidator {
  final FixtureValidator _inner = FixtureValidator();
  var _refreshes = 0;

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    if (token == 'member') {
      return _inner.validate(token, now);
    }
    _refreshes++;
    if (_refreshes == 1) {
      return CredentialValidation.refused;
    }
    return _inner.validate('member-renewed', now);
  }
}

void _closeThatFails() {
  group('a close of the client that its transport fails', () {
    test('in the handshake: the handshake fails with SessionCancelled that holds the failure of the close, and the client stops', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = ThrowingCloseSession(harness.duplex.client);
      // A client of another major version closes the session `version-mismatch` (OT-SES-210).
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '9.0',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await expectLater(
        client.handshake(),
        throwsA(
          isA<SessionCancelled>().having(
            (e) => e.cause,
            'the failure of the close',
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'The transport cannot close.',
            ),
          ),
        ),
      );
      expect(
        session.cancelPendingCalls,
        greaterThan(0),
        reason: 'the client stopped',
      );
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
    });

    test('in the control loop: no error is left uncaught, the loop ends and the client stops', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = ThrowingCloseSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await client.handshake();
      final before = session.cancelPendingCalls;
      // A frame that no answer of a refresh is: the client closes `protocol-violation`, and that close fails. The test fails
      // on an error that nothing handled.
      await harness.duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.hello,
          harness.duplex.server.codec,
          (take) => ProtocolCodec.writeHello(
            harness.duplex.server.codec,
            const Hello('2.1'),
            take,
          ),
        ),
      );
      await _settle();
      expect(session.cancelPendingCalls, greaterThan(before));
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
    });
  });
}

void _securityReview() {
  group('findings of the security review of PR 119', () {
    test('S1: a provider that fails after the session ended is no error that nothing handles, and its text goes nowhere', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final release = Completer<void>();
      var asked = 0;
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async {
          if (++asked == 1) {
            return 'member';
          }
          await release.future;
          throw StateError('the provider fell over: secret text');
        },
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      client.onAuthenticationRefreshFailed(failed.add);
      await client.handshake();
      await _advance(harness, 150000);
      expect(asked, 2, reason: 'the provider is running');
      await client.dispose();
      release.complete();
      await _settle();
      // The test fails on an error of the zone that nothing handled; and nothing was reported of a session that ended.
      expect(failed, isEmpty);
    });

    test('S3: a control write that fails because the peer reset the stream is a protocol violation, not a lost connection (OT-SES-201)', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      var asked = 0;
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => asked++ == 0 ? 'member' : 'member-renewed',
      );
      addTearDown(client.dispose);
      await client.handshake();
      session.control
        ..simulatedPeerReset = StreamResetCode.cancel
        ..failWrites(StateError('the stream was stopped'));
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
      expect(session.loseConnectionCalls, 0);
      expect(session.closeCalls, 1, reason: 'a close code is written');
      expect(client.closeCode, SessionCloseCode.protocolViolation);
    });

    test('N1: a loseConnection that throws still stops the client: the refresh gets the original failure as its cause, and the failure of loseConnection goes to the zone', () async {
      final zoneErrors = <Object>[];
      await runZonedGuarded(() async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        var asked = 0;
        final session = ThrowingLostConnectionSession(
          harness.duplex.client,
          StateError('native close did not release the session'),
        );
        final client = SessionClient(
          transport: session,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
            enableAutoRefresh: false,
          ),
          tokens: (_) async => asked++ == 0 ? 'member' : 'member-renewed',
        );
        addTearDown(client.dispose);
        await client.handshake();
        final before = session.cancelPendingCalls;
        session.control.failWrites(StateError('the write failed'));
        await expectLater(
          client.refreshAuthentication(),
          throwsA(
            isA<SessionCancelled>().having(
              (e) => (e.cause! as StateError).message,
              'cause',
              'the write failed',
            ),
          ),
        );
        expect(
          session.cancelPendingCalls,
          greaterThan(before),
          reason: 'the client stopped',
        );
        // A later call gets the same cause.
        await expectLater(
          client.openCall(const Open('v1/items/get/{id}', [])),
          throwsA(
            isA<SessionCancelled>().having(
              (e) => (e.cause! as StateError).message,
              'cause',
              'the write failed',
            ),
          ),
        );
      }, (error, stack) => zoneErrors.add(error));
      expect(
        zoneErrors,
        hasLength(1),
        reason: 'the failure of loseConnection is loud, not swallowed',
      );
      expect(
        (zoneErrors.single as StateError).message,
        'native close did not release the session',
      );
    });

    test('N2: any PROBLEM that answers an automatic refresh and is refused is reported once, with no problem', () async {
      final peer = _ScriptedPeer(autoRefresh: true);
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      peer.time.advance(const Duration(seconds: 150));
      expect((await peer.readFrame()).type, FrameType.refresh);
      // A PROBLEM whose payload is no problem at all.
      await peer.duplex.server.control.write(
        FrameBytes.encode(
          SessionFrame(FrameType.problem, Uint8List.fromList(const [0xc1])),
        ),
      );
      await _settle();
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
      expect(failed, [isNull]);
    });

    test('S2: the message of a refused refresh holds the status and no text of the peer (OT-SES-404)', () {
      const hostile = Problem(
        status: 401,
        title: '\u001b[31mred\nforged log line',
        type: 'https://elsewhere.example/x',
      );
      expect(
        const AuthenticationRefreshFailed.problem(hostile).toString(),
        'AuthenticationRefreshFailed: 401',
      );
      expect(
        AuthenticationRefreshFailed.problem(ProblemCodes.unauthenticated)
            .toString(),
        'AuthenticationRefreshFailed: 401 unauthenticated',
      );
    });
  });
}

void _reviewRound() {
  group('findings of the quality review of PR 119', () {
    test('a control read that fails while a refresh waits for its answer: the refresh fails with SessionCancelled that holds the failure, and the session is going-away', () async {
      late LostConnectionSession session;
      final peer = _ScriptedPeer(
        autoRefresh: false,
        wrap: (client) => session = LostConnectionSession(client),
      );
      addTearDown(peer.dispose);
      await peer.handshake();
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      session.control.failRead(StateError('the stream broke'));
      await expectLater(
        refresh,
        throwsA(
          isA<SessionCancelled>().having(
            (e) => e.cause,
            'cause',
            isA<StateError>(),
          ),
        ),
      );
      expect(peer.client.closeCode, SessionCloseCode.goingAway);
      expect(session.loseConnectionCalls, 1);
    });

    test('a control read that fails while an automatic refresh waits for its answer reports connection-lost once', () async {
      late LostConnectionSession session;
      final peer = _ScriptedPeer(
        autoRefresh: true,
        wrap: (client) => session = LostConnectionSession(client),
      );
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      peer.time.advance(const Duration(seconds: 150));
      expect((await peer.readFrame()).type, FrameType.refresh);
      session.control.failRead(StateError('the stream broke'));
      await _settle();
      expect(failed, hasLength(1));
      _expectLocal(failed.single, 'connection-lost');
      expect(peer.client.closeCode, SessionCloseCode.goingAway);
    });

    test('a provider that fails after the connection was lost: one connection-lost report, nothing else', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      final release = Completer<void>();
      var asked = 0;
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async {
          if (++asked == 1) {
            return 'member';
          }
          await release.future;
          throw StateError('the provider fell over');
        },
      );
      addTearDown(client.dispose);
      final failed = <Problem?>[];
      client.onAuthenticationRefreshFailed(failed.add);
      await client.handshake();
      await _advance(harness, 150000);
      expect(asked, 2, reason: 'the provider is running');
      session.control.failRead(StateError('the stream broke'));
      await _settle();
      release.complete();
      await _settle();
      expect(failed, hasLength(1));
      _expectLocal(failed.single, 'connection-lost');
    });

    test('a listener that throws does not stop the client: the next refresh is answered, and the error goes to the zone', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        var asked = 0;
        final client = SessionClient(
          transport: harness.duplex.client,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
            enableAutoRefresh: false,
          ),
          tokens: (_) async => asked++ == 0 ? 'member' : 'member-renewed',
        );
        addTearDown(client.dispose);
        client.onAuthenticationRefreshed((_) => throw StateError('a listener'));
        await client.handshake();
        harness.time.advance(const Duration(seconds: 10));
        expect(
          await client.refreshAuthentication(),
          const Duration(seconds: 300),
        );
        expect(client.closeCode, isNull);
      }, (error, stack) => errors.add(error));
      expect(errors, hasLength(1));
      expect((errors.single as StateError).message, 'a listener');
    });

    test(
      'a call opened after an ordinary close fails at once and opens no stream',
      () async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        final session = FailableControlSession(harness.duplex.client);
        final client = SessionClient(
          transport: session,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
            enableAutoRefresh: false,
          ),
          tokens: (_) async => 'member',
        );
        addTearDown(client.dispose);
        await client.handshake();
        await harness.duplex.client.close(SessionCloseCode.done);
        await expectLater(
          client.openCall(const Open('v1/items/get/{id}', [])),
          throwsA(isA<SessionCancelled>()),
        );
        expect(session.openStreamCalls, 0);
      },
    );

    test('a close of the client that its transport fails reaches a refresh that waits as its cause', () async {
      late ThrowingCloseSession session;
      final peer = _ScriptedPeer(
        autoRefresh: false,
        wrap: (client) => session = ThrowingCloseSession(client),
      );
      addTearDown(peer.dispose);
      await peer.handshake();
      final refresh = peer.client.refreshAuthentication();
      expect((await peer.readFrame()).type, FrameType.refresh);
      // A REFRESHED whose lifetime is no lifetime: the client closes protocol-violation, and the transport fails that close.
      await peer.duplex.server.control.write(
        FrameBytes.encodePayload(
          FrameType.refreshed,
          peer.duplex.server.codec,
          (take) => ProtocolCodec.writeRefreshed(
            peer.duplex.server.codec,
            const Refreshed(0),
            take,
          ),
        ),
      );
      await expectLater(
        refresh,
        throwsA(
          isA<SessionCancelled>().having(
            (e) => (e.cause! as StateError).message,
            'cause',
            'The transport cannot close.',
          ),
        ),
      );
      expect(session.cancelPendingCalls, greaterThan(0));
    });

    test('an automatic refresh answered with a status outside OT-SES-401 is reported once, with no problem', () async {
      final peer = _ScriptedPeer(autoRefresh: true);
      addTearDown(peer.dispose);
      await peer.handshake();
      final failed = <Problem?>[];
      peer.client.onAuthenticationRefreshFailed(failed.add);
      peer.time.advance(const Duration(seconds: 150));
      expect((await peer.readFrame()).type, FrameType.refresh);
      await peer.writeProblem(ProblemCodes.create(418, 'teapot'));
      await _settle();
      expect(peer.client.closeCode, SessionCloseCode.protocolViolation);
      expect(failed, [isNull]);
    });

    test(
      'a refresh after a lost connection gets the cause, as a call does',
      () async {
        final harness = SessionHarness.startReady();
        addTearDown(harness.dispose);
        final session = LostConnectionSession(harness.duplex.client);
        final client = SessionClient(
          transport: session,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
            enableAutoRefresh: false,
          ),
          tokens: (_) async => 'member',
        );
        addTearDown(client.dispose);
        await client.handshake();
        session.control.failRead(StateError('the stream broke'));
        await _settle();
        await expectLater(
          client.refreshAuthentication(),
          throwsA(
            isA<SessionCancelled>().having(
              (e) => (e.cause! as StateError).message,
              'cause',
              'the stream broke',
            ),
          ),
        );
      },
    );

    test('a call in flight when the connection is lost: its read ends at once, and the session reports going-away (OT-SES-264)', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = LostConnectionSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await client.handshake();
      // A server-stream call that the handler holds: its read is pending when the connection is lost.
      harness.handler.holds['v1/items/watch/{id}'] = Completer<void>();
      final stream = await client.openCall(
        Open('v1/items/watch/{id}', [
          OpenParameter('id', UuidSlotValue(itemId)),
        ]),
      );
      final read = stream.read();
      await pump();
      session.control.failRead(StateError('the stream broke'));
      expect(await read.timeout(const Duration(seconds: 5)), isNull);
      expect(client.closeCode, SessionCloseCode.goingAway);
    });

    test('the going-away of a lost connection is not replaced by a code that the transport records later', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final session = FailableControlSession(harness.duplex.client);
      final client = SessionClient(
        transport: session,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (_) async => 'member',
      );
      addTearDown(client.dispose);
      await client.handshake();
      session.control.failRead(StateError('the stream broke'));
      await _settle();
      await harness.duplex.client.close(SessionCloseCode.done);
      expect(client.closeCode, SessionCloseCode.goingAway);
    });
  });
}
