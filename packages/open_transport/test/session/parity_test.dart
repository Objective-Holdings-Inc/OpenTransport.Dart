// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/fixture_validator.dart';
import 'support/harness.dart';

void main() {
  test('appendix A client defaults match SignalR parity', () {
    final options = SessionClientOptions(catalogVersion: '2.1');
    expect(options.enableAutoRefresh, isTrue);
    expect(
      options.refreshBeforeExpiration,
      const Duration(minutes: SessionLimits.refreshBeforeExpirationMinutes),
    );
    final server = SessionOptions();
    expect(
      server.maximumCredentialLifetime,
      const Duration(hours: SessionLimits.maximumCredentialLifetimeHours),
    );
    expect(
      server.expiryGrace,
      const Duration(seconds: SessionLimits.expiryGraceSeconds),
    );
    expect(
      identical(server.refreshPolicy, DefaultRefreshPolicy.instance),
      isTrue,
    );
  });

  test('appendix A refreshAuthentication and events', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final calls = <bool>[];
    final tokens = ['member', 'member-renewed'];
    var i = 0;
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (forceRefresh) async {
        calls.add(forceRefresh);
        return tokens[i++];
      },
    );
    addTearDown(client.dispose);
    Duration? refreshedLifetime;
    Problem? failed;
    client
      ..onAuthenticationRefreshed((lifetime) => refreshedLifetime = lifetime)
      ..onAuthenticationRefreshFailed((problem) => failed = problem);
    await client.handshake();
    expect(client.lifetime, const Duration(seconds: 300));
    expect(calls, [false]);
    harness.time.advance(const Duration(seconds: 10));
    final lifetime = await client.refreshAuthentication();
    expect(lifetime, const Duration(seconds: 300));
    expect(refreshedLifetime, lifetime);
    expect(failed, isNull);
    expect(calls, [false, false]);
  });

  test(
    'appendix A AccessTokenProvider never sends the same token twice',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      var calls = 0;
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
          enableAutoRefresh: false,
        ),
        tokens: (forceRefresh) async {
          calls++;
          if (calls == 1) {
            return 'member';
          }
          return forceRefresh ? 'member-renewed' : 'member';
        },
      );
      addTearDown(client.dispose);
      await client.handshake();
      harness.time.advance(const Duration(seconds: 10));
      final lifetime = await client.refreshAuthentication();
      expect(lifetime, const Duration(seconds: 300));
      expect(calls, 3);
    },
  );

  test('appendix A authenticationRefreshFailed keeps the session', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final tokens = ['member', 'refused'];
    var i = 0;
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (_) async => tokens[i++],
    );
    addTearDown(client.dispose);
    Problem? failed;
    client.onAuthenticationRefreshFailed((problem) => failed = problem);
    await client.handshake();
    await expectLater(
      client.refreshAuthentication(),
      throwsA(isA<AuthenticationRefreshFailed>()),
    );
    expect(failed?.title, 'unauthenticated');
    expect(failed?.status, 401);
    expect(client.closeCode, isNull);
    expect(harness.server.closeCode, isNull);
  });

  test(
    'appendix A auto-refresh schedules at half of three hundred seconds',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      final tokens = ['member', 'member-renewed'];
      var i = 0;
      final refreshed = Completer<Duration>();
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async => tokens[i++],
      );
      addTearDown(client.dispose);
      client.onAuthenticationRefreshed((lifetime) {
        if (!refreshed.isCompleted) {
          refreshed.complete(lifetime);
        }
      });
      await client.handshake();
      harness.time.advance(const Duration(seconds: 150));
      final lifetime = await refreshed.future.timeout(
        const Duration(seconds: 2),
      );
      expect(lifetime, const Duration(seconds: 300));
    },
  );

  test('appendix A onCredentialRefreshed runs after accept', () async {
    final seen = Completer<SessionPrincipal>();
    final harness = SessionHarness.startReady(
      onCredentialRefreshed: (principal) {
        if (!seen.isCompleted) {
          seen.complete(principal);
        }
      },
    );
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.advance(const Duration(seconds: 10));
    await harness.writeRefresh('member-renewed');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);
    final principal = await seen.future.timeout(const Duration(seconds: 2));
    expect(principal.subject, 's1');
  });

  test('appendix A stale refresh asks forceRefresh on the provider', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final forces = <bool>[];
    var step = 0;
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (forceRefresh) async {
        forces.add(forceRefresh);
        step++;
        switch (step) {
          case 1:
            return 'member';
          case 2:
            return 'member-stale';
          default:
            return 'member-renewed';
        }
      },
    );
    addTearDown(client.dispose);
    await client.handshake();
    harness.time.advance(const Duration(seconds: 10));
    await expectLater(
      client.refreshAuthentication(),
      throwsA(isA<AuthenticationRefreshFailed>()),
    );
    expect(forces, [false, false]);
    final lifetime = await client.refreshAuthentication();
    expect(lifetime, const Duration(seconds: 300));
    expect(forces, [false, false, true]);
  });

  test(
    'OT-SES-258 client-refresh-backoff waits 5s then 10s then 20s',
    () async {
      final harness = SessionHarness.startReady(validator: _BackoffValidator());
      addTearDown(harness.dispose);
      var tokenIndex = 0;
      final client = SessionClient(
        transport: harness.duplex.client,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          clock: harness.time,
        ),
        tokens: (_) async {
          tokenIndex++;
          if (tokenIndex == 1) {
            return 'member';
          }
          return 'member-renewed-$tokenIndex';
        },
      );
      addTearDown(client.dispose);
      final refreshed = Completer<Duration>();
      client.onAuthenticationRefreshed((lifetime) {
        if (!refreshed.isCompleted) {
          refreshed.complete(lifetime);
        }
      });
      await client.handshake();
      harness.time.advance(const Duration(seconds: 150));
      await pump();
      harness.time.advance(const Duration(milliseconds: 4999));
      await pump();
      expect(refreshed.isCompleted, isFalse);
      harness.time.advance(const Duration(milliseconds: 1));
      await pump();
      harness.time.advance(const Duration(milliseconds: 9999));
      await pump();
      expect(refreshed.isCompleted, isFalse);
      harness.time.advance(const Duration(milliseconds: 1));
      await pump();
      harness.time.advance(const Duration(milliseconds: 19999));
      await pump();
      expect(refreshed.isCompleted, isFalse);
      harness.time.advance(const Duration(milliseconds: 1));
      final lifetime = await refreshed.future.timeout(
        const Duration(seconds: 2),
      );
      expect(lifetime, const Duration(seconds: 300));
    },
  );
}

final class _BackoffValidator implements CredentialValidator {
  int _refreshes = 0;
  final FixtureValidator _inner = FixtureValidator();

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    if (token == 'member') {
      return _inner.validate(token, now);
    }
    _refreshes++;
    if (_refreshes <= 3) {
      return CredentialValidation.refused;
    }
    return _inner.validate('member-renewed', now);
  }
}
