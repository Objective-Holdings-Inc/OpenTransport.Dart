// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// OT-SES-225: the session closes `auth-expired` once the credential's expiry plus grace has passed,
/// whenever the expiry timer fires. A system timer counts whole milliseconds on a monotonic clock and
/// the server reads the wall clock, so the callback can run before the deadline; it must then wait
/// for the remainder and not leave the session open. The fixture credential lives 300 s and the grace
/// is 5 s, so the deadline is 305 s after the start.
void main() {
  const deadline = Duration(seconds: 305);

  // Longer than every lead below: a timer that fires this long before its due time.
  const earliness = Duration(milliseconds: 100);

  for (final milliseconds in [305000, 400000]) {
    test('OT-SES-225 a timer at or after the deadline closes auth-expired '
        '($milliseconds ms)', () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(Duration(milliseconds: milliseconds));
      await harness.waitClosed(SessionCloseCode.authExpired);
    });
  }

  test(
    'OT-SES-225 the session stays open a microsecond short of the deadline',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(deadline - const Duration(microseconds: 1));
      await pump();
      expect(harness.server.closeCode, isNull);
      expect(harness.duplex.server.closeCode, isNull);
      harness.time.advance(const Duration(microseconds: 1));
      await harness.waitClosed(SessionCloseCode.authExpired);
    },
  );

  for (final leadMicroseconds in [1, 500, 999, 1000, 50000]) {
    test('OT-SES-225 a timer that fires $leadMicroseconds us before the '
        'deadline still closes auth-expired at it', () async {
      final lead = Duration(microseconds: leadMicroseconds);
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.timerEarliness = earliness;
      harness.time.advance(deadline - lead);
      await pump();
      expect(harness.server.closeCode, isNull);

      // One microsecond short of the deadline: the early timer fires again, the session is open.
      harness.time.advance(lead - const Duration(microseconds: 1));
      await pump();
      expect(harness.server.closeCode, isNull);

      harness.time.advance(_roundUp(lead));
      await harness.waitClosed(SessionCloseCode.authExpired);
    });
  }

  test(
    'OT-SES-225 a refresh that lands while an early fire is pending keeps the '
    'session until the new deadline',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.timerEarliness = earliness;
      // The early callback is collected and has not run yet when the refresh is accepted.
      harness.time.advance(
        deadline - const Duration(microseconds: 500),
        invoke: false,
      );
      await harness.writeRefresh('member-renewed');
      final refreshed = await harness.readControl();
      expect(refreshed?.type, FrameType.refreshed);
      harness.time.invokeQueued();
      await pump();
      expect(harness.server.closeCode, isNull);

      harness.time.advance(const Duration(seconds: 304));
      await pump();
      expect(harness.server.closeCode, isNull);
      harness.time.advance(const Duration(seconds: 1));
      await harness.waitClosed(SessionCloseCode.authExpired);
    },
  );

  test('OT-SES-225 a refresh after an early fire keeps the session until the '
      'new deadline', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.timerEarliness = earliness;
    harness.time.advance(deadline - const Duration(microseconds: 500));
    await pump();
    expect(harness.server.closeCode, isNull);

    // The early fire waits for the remainder; a refresh that lands now replaces that wait.
    await harness.writeRefresh('member-renewed');
    final refreshed = await harness.readControl();
    expect(refreshed?.type, FrameType.refreshed);

    harness.time.advance(const Duration(seconds: 304));
    await pump();
    expect(harness.server.closeCode, isNull);
    harness.time.advance(const Duration(seconds: 1));
    await harness.waitClosed(SessionCloseCode.authExpired);
  });

  // The wait after an early fire is a whole millisecond or more. A system timer drops the fraction
  // of a millisecond, so a wait of 0.4 ms would be a timer of 0 ms that fires at once, finds the
  // clock still early and arms again, which repeats until the clock reaches the deadline.
  test('OT-SES-225 an early fire arms one timer of a whole millisecond and '
      'does not spin', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    await harness.handshake();
    harness.time.timerEarliness = const Duration(microseconds: 500);
    final before = harness.time.timersCreated;
    harness.time.advance(deadline - const Duration(microseconds: 400));
    await pump();
    final created = harness.time.timersCreated;
    expect(created, before + 1, reason: 'one early fire arms one timer');

    harness.time.advance(Duration.zero);
    await pump();
    expect(harness.time.timersCreated, created, reason: 'no time passed');
    harness.time.advance(const Duration(microseconds: 100));
    await pump();
    expect(harness.server.closeCode, isNull);
    expect(harness.time.timersCreated, created, reason: 'armed again early');

    harness.time.advance(const Duration(microseconds: 400));
    await harness.waitClosed(SessionCloseCode.authExpired);
    expect(harness.time.timersCreated, created, reason: 'armed more than once');
  });

  test('OT-SES-225 many sessions whose timers fire early all close '
      'auth-expired', () async {
    const count = 200;
    final harnesses = <SessionHarness>[];
    for (var i = 0; i < count; i++) {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      harnesses.add(harness);
      await harness.handshake();
      harness.time.timerEarliness = earliness;
    }

    // Each session's timer fires at its own distance (40 us apart) before its deadline.
    for (var i = 0; i < count; i++) {
      harnesses[i].time.advance(deadline - Duration(microseconds: 1 + i * 40));
    }
    await pump();
    expect(harnesses.every((h) => h.server.closeCode == null), isTrue);

    // Past every deadline: the longest lead is 7,961 us, under 8 ms.
    for (final harness in harnesses) {
      harness.time.advance(const Duration(milliseconds: 8));
    }
    for (final harness in harnesses) {
      await harness.waitClosed(SessionCloseCode.authExpired);
    }
  });
}

/// The next whole millisecond: the longest the server waits again, and the shortest that reaches the
/// deadline.
Duration _roundUp(Duration lead) =>
    Duration(milliseconds: (lead.inMicroseconds + 999) ~/ 1000);
