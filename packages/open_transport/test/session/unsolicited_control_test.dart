// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/fake_clock.dart';
import 'support/forwarding_session.dart';
import 'support/harness.dart';

/// OT-SES-262: the client refuses a `REFRESHED` or a control `PROBLEM` that answers no `REFRESH` of its own, and acts on
/// nothing (the five client scenarios of `refresh.json`; issue 53).
void main() {
  for (final transport in SessionTransportKind.values) {
    group('OT-SES-262 on ${transport.name}', () {
      test('client-unsolicited-refreshed', () async {
        final rig = await _Rig.ready(transport);
        // The scenario's 300 s is also the handshake's: a different value shows that the lifetime is not replaced.
        await rig.writeRefreshed(600000000);
        await rig.expectRefused();
      });

      test('client-unsolicited-control-problem', () async {
        final rig = await _Rig.ready(transport);
        await rig.writeProblem(409, 'stale-credential');
        await rig.expectRefused();
      });

      test('client-refreshed-on-anonymous-session', () async {
        final rig = await _Rig.ready(transport, anonymous: true);
        await rig.writeRefreshed(7200000000);
        await rig.expectRefused();
      });

      test('client-second-refreshed-after-the-answer', () async {
        final rig = await _Rig.ready(transport);
        // Past the 5 s of the server's refresh rate limit, which counts from the handshake.
        rig.harness.time.advance(const Duration(seconds: 150));
        expect(
          await rig.client.refreshAuthentication(),
          const Duration(seconds: 300),
        );
        expect(rig.refreshed, [const Duration(seconds: 300)]);
        await rig.writeRefreshed(600000000);
        await rig.expectRefused(refreshedBefore: 1);
        expect(rig.refreshed, [const Duration(seconds: 300)]);
        expect(rig.client.lifetime, const Duration(seconds: 300));
      });

      test('client-refreshed-after-a-refused-refresh', () async {
        final rig = await _Rig.ready(transport, tokens: ['member', 'refused']);
        await expectLater(
          rig.client.refreshAuthentication(),
          throwsA(isA<AuthenticationRefreshFailed>()),
        );
        expect(rig.failed, hasLength(1));
        expect(rig.client.closeCode, isNull);
        await rig.writeRefreshed(300000000);
        await rig.expectRefused(failedBefore: 1);
      });
    });
  }

  for (final transport in SessionTransportKind.values) {
    group('a control write that fails ends the session on ${transport.name}', () {
      test(
        'the refresh reports SessionCancelled, and a later one too (issue 75)',
        () async {
          final rig = await _Rig.ready(transport, failRefreshWrite: true);
          await expectLater(
            rig.client.refreshAuthentication(),
            throwsA(isA<SessionCancelled>()),
          );
          await expectLater(
            rig.client.refreshAuthentication(),
            throwsA(isA<SessionCancelled>()),
          );
          expect(rig.refreshed, isEmpty);
          expect(rig.failed, isEmpty);
        },
      );

      test(
        'the automatic refresh ends it without an unhandled error (issue 75)',
        () async {
          final rig = await _Rig.ready(
            transport,
            failRefreshWrite: true,
            autoRefresh: true,
          );
          rig.advance(const Duration(seconds: 150));
          await pump();
          expect(rig.clientClock.pendingTimers, 0);
          await expectLater(
            rig.client.refreshAuthentication(),
            throwsA(isA<SessionCancelled>()),
          );
        },
      );

      test(
        'an answer that came before the write threw is applied once, the '
        'caller gets SessionCancelled and no timer is armed (issue 75)',
        () async {
          final rig = await _Rig.ready(
            transport,
            answerThenFailRefreshWrite: true,
            autoRefresh: true,
          );
          // The renewed token needs a newer `iat` than the first, which the default refresh policy requires, and
          // 6 s is short of the automatic refresh, so this call is the one whose write fails.
          rig.advance(const Duration(seconds: 6));
          await expectLater(
            rig.client.refreshAuthentication(),
            throwsA(isA<SessionCancelled>()),
          );
          expect(rig.refreshed, [const Duration(seconds: 300)]);
          expect(rig.clientClock.pendingTimers, 0);
          // The answer was read while the flag stood: the client did not close as a protocol violation.
          expect(rig.client.closeCode, isNull);
        },
      );

      test(
        'a frame that was read in the turn the client stopped is not acted on '
        '(issue 75)',
        () async {
          // The loop waits on the gate; the REFRESHED that answers no REFRESH arrives and the client stops in the
          // same turn, so the read wins the race with the stop.
          final gate = Completer<Uint8List?>();
          final rig = await _Rig.ready(transport, readGate: gate);
          gate.complete(
            FrameBytes.encodePayload(
              FrameType.refreshed,
              rig.harness.duplex.client.codec,
              (take) => ProtocolCodec.writeRefreshed(
                rig.harness.duplex.client.codec,
                const Refreshed(600000000),
                take,
              ),
            ),
          );
          final stopped = rig.client.dispose();
          await stopped;
          await pump();
          expect(rig.client.closeCode, isNull);
          expect(rig.client.lifetime, rig._lifetimeBefore);
          expect(rig.refreshed, isEmpty);
        },
      );
    });
  }
}

/// A client past its handshake against the harness server, which also writes the unsolicited frames.
final class _Rig {
  _Rig._(this.harness, this.client, this.clientClock, this.control);

  final SessionHarness harness;
  final SessionClient client;

  /// The clock of the client alone, so a test can count its timers.
  final FakeSessionClock clientClock;

  /// The control stream of the client, where a test sets faults.
  final _FaultyControl control;
  final List<Duration> refreshed = [];
  final List<Problem> failed = [];
  late final Duration _lifetimeBefore;

  static Future<_Rig> ready(
    SessionTransportKind transport, {
    bool anonymous = false,
    bool failRefreshWrite = false,
    bool answerThenFailRefreshWrite = false,
    bool autoRefresh = false,
    Completer<Uint8List?>? readGate,
    List<String> tokens = const ['member', 'member-renewed'],
  }) async {
    final harness = SessionHarness.startReady(
      transport: transport,
      allowAnonymous: anonymous,
    );
    addTearDown(harness.dispose);
    var next = 0;
    final clientClock = FakeSessionClock(harnessStart);
    final control = _FaultyControl(harness.duplex.client.control)
      ..readGate = readGate;
    final answered = Completer<void>();
    if (failRefreshWrite || answerThenFailRefreshWrite) {
      control.failRefreshWrite = true;
    }
    if (answerThenFailRefreshWrite) {
      control.throwAfter = answered.future;
    }
    final client = SessionClient(
      transport: _FaultySession(harness.duplex.client, control),
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: clientClock,
        enableAutoRefresh: autoRefresh,
      ),
      tokens: anonymous ? null : (_) async => tokens[next++],
    );
    addTearDown(client.dispose);
    final rig = _Rig._(harness, client, clientClock, control);
    client
      ..onAuthenticationRefreshed((lifetime) {
        rig.refreshed.add(lifetime);
        if (!answered.isCompleted) {
          answered.complete();
        }
      })
      ..onAuthenticationRefreshFailed((problem) {
        rig.failed.add(problem);
        // A refusal ends the wait for an answer, so a test that expected one fails at once.
        if (!answered.isCompleted) {
          answered.complete();
        }
      });
    await client.handshake();
    rig._lifetimeBefore = client.lifetime!;
    return rig;
  }

  /// Moves the clock of the server and the clock of the client on together.
  void advance(Duration delta) {
    harness.time.advance(delta);
    clientClock.advance(delta);
  }

  Future<void> writeRefreshed(int expiresInMicroseconds) => _writeFromServer(
    FrameType.refreshed,
    (take) => ProtocolCodec.writeRefreshed(
      harness.duplex.server.codec,
      Refreshed(expiresInMicroseconds),
      take,
    ),
  );

  Future<void> writeProblem(int status, String title) => _writeFromServer(
    FrameType.problem,
    (take) => ProtocolCodec.writeProblem(
      harness.duplex.server.codec,
      ProblemCodes.create(status, title),
      take,
    ),
  );

  Future<void> _writeFromServer(
    FrameType type,
    WireReason Function(void Function(Uint8List bytes) take) write,
  ) => harness.duplex.server.control.write(
    FrameBytes.encodePayload(type, harness.duplex.server.codec, write),
  );

  /// The client closed `protocol-violation` and acted on nothing: its lifetime is the one of the handshake and no
  /// refresh or failed refresh was reported beyond the [refreshedBefore] and [failedBefore] of earlier answers.
  Future<void> expectRefused({
    int refreshedBefore = 0,
    int failedBefore = 0,
  }) async {
    await harness.duplex.client.whenClosed.timeout(const Duration(seconds: 2));
    expect(client.closeCode, SessionCloseCode.protocolViolation);
    expect(client.lifetime, _lifetimeBefore);
    expect(
      refreshed,
      hasLength(refreshedBefore),
      reason: 'no refresh is reported',
    );
    expect(
      failed,
      hasLength(failedBefore),
      reason: 'no failed refresh is reported',
    );
  }
}

/// A [DuplexSession] whose control stream is [_FaultyControl].
final class _FaultySession extends ForwardingDuplexSession {
  _FaultySession(super.inner, this.control);

  @override
  final _FaultyControl control;
}

/// The control stream of the client with the faults of a failing transport.
final class _FaultyControl extends ForwardingDuplexStream {
  _FaultyControl(super.inner);

  /// Whether the write of a `REFRESH` throws.
  bool failRefreshWrite = false;

  /// When set, the `REFRESH` reaches the peer first, and the write throws once this completes: a write
  /// that fails after its bytes left and its answer was read.
  Future<void>? throwAfter;

  /// A read from the third on waits for this, so a test chooses the turn in which the control loop reads a
  /// frame (the first two reads are the server's `HELLO` and `AUTHENTICATED` of the handshake).
  Completer<Uint8List?>? readGate;
  int _reads = 0;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) async {
    if (frame[0] == FrameType.refresh.wire && failRefreshWrite) {
      final after = throwAfter;
      if (after != null) {
        await inner.write(frame, terminal: terminal, abandon: abandon);
        await after;
      }
      throw StateError('the control write failed');
    }
    return inner.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<Uint8List?> read() {
    _reads++;
    final gate = readGate;
    return gate != null && _reads > 2 ? gate.future : inner.read();
  }
}
