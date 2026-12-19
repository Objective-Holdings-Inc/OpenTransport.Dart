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
import 'support/desk_catalog.dart';
import 'support/fixture_validator.dart';
import 'support/harness.dart';
import 'support/holding_session.dart';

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
    'handshake-validation-deadline-expires',
    'handshake-validation-deadline-is-the-handshake-budget',
    'handshake-validation-throw-closes',
    // OT-SES-005, OT-SES-224, OT-SES-944 (issue 117): the options outside their bounds are refused when the server is built; the cap
    // and the drain of the host are the slots of `SessionSlots` that `SessionConnect.accept` takes (connect_test.dart); a
    // validation that returns near the end of the handshake budget is judged (OT-SES-227); the server is ready from the
    // moment it hands AUTHENTICATED to the transport (OT-SES-223). `max-sessions-unset-refused` is the required parameter.
    'connect-over-the-session-cap-is-503',
    'connect-while-the-host-drains-is-503',
    'handshake-validation-returns-near-the-deadline-accepted',
    'handshake-validation-returns-near-the-deadline-refused',
    'max-sessions-below-one-refused',
    'max-sessions-unset-refused',
    'terminal-write-deadline-zero-refused',
    'terminal-write-deadline-negative-refused',
    'terminal-write-deadline-above-30-seconds-refused',
    'terminal-write-deadline-at-30-seconds-accepted',
    'maximum-credential-lifetime-below-30-seconds-refused',
    'maximum-credential-lifetime-above-24-hours-refused',
    'stream-after-authenticated-is-served-when-the-write-completes-late',
    // OT-SES-111, walked on the client in client_refresh_floor_test.dart (issue 117): `expiresIn` is greater than zero and at most
    // 24 hours, and a reader refuses another value.
    'authenticated-expires-in-at-the-ceiling-is-read',
    'authenticated-expires-in-above-the-ceiling-closes',
    'authenticated-expires-in-zero-closes',
    // OT-SES-242, OT-SES-240 (issue 123): how a client reads the close of its transport, walked where the transport is: the
    // WebSocket (websocket_duplex_test.dart), WebTransport (native_duplex_test.dart) and the browser (browser_duplex_test.dart).
    'client-reads-a-close-with-no-reason-as-going-away',
    'client-reads-a-done-close',
    'client-reads-a-close-whose-reason-is-not-its-name',
    'client-reads-a-code-outside-the-table',
    // OT-SES-930, section 12 (issue 101): a server is refused at construction above 16 MiB (session_buffer_test.dart).
    'session-buffer-bytes-above-16-mib-refused',
    // Walked step by step on both transports in anonymous_test.dart.
    'anonymous-session',
    // OT-SES-226: the anonymous expiry is measured from the send of AUTHENTICATED (issue 52).
    'anonymous-expiry-from-authenticated',
    // OT-SES-316, OT-CAT-120: Welcome (`roles: null`) is served with no principal; Get and the items
    // channel stay 401. Walked in anonymous_test.dart.
    'anonymous-operation',
    'anonymous-operation-on-authenticated-session',
  };

  // server-keep-alive sends a QUIC PING (WebTransport) then a WebSocket ping.
  // This slice has no transport binding, so the scenario waits for that package.
  const sessionLaterSlice = {
    'client-close',
    'unidirectional-stream-refused',
    'server-opened-stream-refused',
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
    'refresh-demotes-keeps-null-roles-stream',
    'refresh-demote-deadline-expires',
    'refresh-hook-throw-closes',
    'refresh-validation-deadline-expires',
    'refresh-validation-refusal-keeps-session',
    // OT-SES-262, walked on both transports in unsolicited_control_test.dart (issue 53).
    'client-unsolicited-refreshed',
    'client-unsolicited-control-problem',
    'client-refreshed-on-anonymous-session',
    'client-second-refreshed-after-the-answer',
    'client-refreshed-after-a-refused-refresh',
    // OT-SES-263, OT-SES-264 and OT-SES-412, walked on the client in client_local_problems_test.dart (issue 103): the token
    // provider that throws (and its schedule), the two reserved problems, the control stream that is lost and the write of a
    // REFRESH that fails.
    'client-token-provider-throws-on-automatic-refresh',
    'client-refresh-answered-with-a-local-problem-closes',
    'client-automatic-refresh-answered-with-a-local-problem-closes',
    'client-loses-its-control-stream-and-ends-the-session',
    'client-refresh-write-fails-ends-the-session',
    // OT-SES-111 and OT-SES-265 (issues 117 and 120), walked in client_refresh_floor_test.dart: a lifetime above 24 hours, and the
    // floor of ten seconds after a lifetime that is shorter (the backoff of a refusal is not the floor).
    'client-refreshed-above-the-ceiling-closes',
    'client-refresh-floor-after-a-short-lifetime',
    'client-refresh-floor-after-a-short-first-lifetime',
    'client-refresh-backoff-after-a-refusal-is-not-the-floor',
  };

  const refreshLaterSlice = {
    'refresh-websocket-fallback',
    'refresh-during-record-stream',
    'refresh-demote-unary-finishes',
  };

  test('OT-SES session.json in-slice ids are known', () {
    _assertFile('session.json', sessionInSlice, sessionLaterSlice);
  });

  // Every scenario of the spec that names anonymous is classified: one this library walks, or a server subject that
  // is out of scope. A new anonymous scenario, or one whose subject is not a server, fails here until it is classified.
  // REST-only anonymous scenarios (OT-SES-830) stay out of scope — this library has no REST stack (issue 90).
  test('every anonymous scenario of the spec is walked or a classified server subject', () {
    const walked = {
      'session.json': {
        'anonymous-session',
        'anonymous-expiry-from-authenticated',
        'anonymous-operation',
        'anonymous-operation-on-authenticated-session',
      },
      'refresh.json': {'client-refreshed-on-anonymous-session'},
    };
    const serverOutOfScope = {
      'rest.json': {
        'rest-anonymous-operation',
        'rest-anonymous-operation-refused-token',
        'rest-anonymous-operation-malformed-authorization',
      },
      'limits.json': {'anonymous-message-over-operation-limit'},
    };
    final root = locateSpec(Directory.current);
    final problems = <String>[];
    var classified = 0;
    var scenarioFiles = 0;
    // Every file of conformance/scenarios that holds scenarios, so a new anonymous scenario in another file cannot go
    // unclassified. The catalog and the schema of the folder hold no `scenarios` list.
    final files =
        Directory('${root.path}/conformance/scenarios')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final document = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      final scenarios = document['scenarios'];
      if (scenarios is! List<Object?>) {
        continue;
      }
      scenarioFiles++;
      final file = f.uri.pathSegments.last;
      final anonymous = {
        for (final raw in scenarios)
          if ((raw! as Map<String, Object?>)['id']! as String case final id
              when id.contains('anonymous'))
            id: (raw as Map<String, Object?>)['subject'],
      };
      final outOfScope = serverOutOfScope[file] ?? const <String>{};
      for (final entry in anonymous.entries) {
        if ((walked[file] ?? const <String>{}).contains(entry.key)) {
          classified++;
        } else if (outOfScope.contains(entry.key)) {
          classified++;
          if (entry.value != 'server') {
            problems.add(
              '$file::${entry.key} is classified out of scope but its subject is ${entry.value}',
            );
          }
        } else {
          problems.add('$file::${entry.key} is not classified');
        }
      }
      for (final id in outOfScope) {
        if (!anonymous.containsKey(id)) {
          problems.add('$file is missing the classified id $id');
        }
      }
    }
    expect(
      scenarioFiles,
      greaterThanOrEqualTo(3),
      reason: 'the scenario files were not found',
    );
    expect(problems, isEmpty);
    // Five walked scenarios and four REST/limits server subjects, the whole of what the spec names anonymous.
    expect(classified, 9);
  });

  test('OT-SES refresh.json in-slice ids are known', () {
    _assertFile('refresh.json', refreshInSlice, refreshLaterSlice);
  });

  // The five scenarios of OpenTransport.NET PR 172, walked through the generated client of the spec's scenario
  // catalog against a scripted record hub (open_transport_generator/test/generated_record_scenarios_test.dart).
  const recordInSlice = {
    'stale-patch-conflict',
    'refused-patch-kept-open',
    'patch-validation',
    'deleted-by-another-writer',
    'stop-watching',
  };

  // The Dart session server has no record hub of its own (an operation handler plays it), so the scenarios that
  // judge the server's record behaviour wait for one.
  const recordLaterSlice = {
    'open-update-delete',
    'open-create',
    'open-unknown-id',
    'open-forbidden',
    'client-end-keeps-watching',
    // The races of the open of a record hub and its refusals (issue 117): the Dart session server has no record hub either.
    'open-race-change-during-the-open',
    'open-race-delete-during-the-open',
    'open-race-refused-open-reveals-nothing',
    'record-client-stops-listening-and-keeps-following',
    'record-open-refusal-the-peer-never-reads-resets-internal-error',
  };

  test('OT-SES record-hub.json in-slice ids are known', () {
    _assertFile('record-hub.json', recordInSlice, recordLaterSlice);
  });

  // Every scenario of hubs.json is classified. The session-only hub scenarios (OT-CAT-061) are walked in
  // hub_session_only_test.dart and, through the generated client, in generated_session_only_hub_test.dart; the client
  // side of the three client-channel scenarios is walked in hubs_client_channel_test.dart, and the scenarios whose subject
  // is the server and that the session server can run (one channel per hub and session, the roles, a hub without push, the
  // frames of a channel, a session of its own) in hubs_client_channel_server_test.dart.
  const hubsWalked = {
    'client-channel-push',
    'push-of-another-operation',
    'hub-session-only-unary',
    'hub-session-only-server-stream',
    'hub-session-only-client-stream',
    'hub-session-only-needs-a-principal',
    'client-channel-second-open',
    'client-channel-cancel-then-reopen',
    'client-channel-forbidden',
    'client-channel-with-role',
    'client-channel-empty-roles-forbidden',
    'client-channel-empty-roles-unauthenticated',
    'client-channel-of-hub-without-push',
    'client-channel-message-refused',
    'hub-state-per-session',
    'client-channel-too-slow',
    'client-channel-push-before-ready',
  };

  // `client-channel-push-before-ready` is walked in two halves: the client's in hubs_client_channel_test.dart, and the
  // server's (the call a hub makes before the OPEN is never queued, OT-SES-613) in client_channel_host_test.dart, as is
  // `client-channel-too-slow`. No scenario of hubs.json is left as a gap.

  test('OT-CAT-061 hubs.json: every scenario is walked or a named gap', () {
    _assertFile('hubs.json', hubsWalked, const <String>{});
  });

  // The `uri-*` scenarios of operations.json (OT-WIRE-420 to 422, design lock C18). `uri-round-trip` has a client
  // subject and is walked through the generated client in
  // open_transport_generator/test/generated_uri_scenarios_test.dart. The four others judge what a server answers to a
  // request it reads; this library has no typed server (the session server hands the bytes to a handler), so they are
  // classified out of scope, never passed by omission. The reason the generated reader gives for each, which decides
  // the answer a typed server would give, is checked in the same generator test and is not a walk of the scenario.
  test('every uri scenario of operations.json is walked or a classified server subject', () {
    const walked = {'uri-round-trip'};
    const serverOutOfScope = {
      'uri-relative-reference',
      'uri-with-a-space',
      'uri-wrong-type',
      'uri-null-in-a-non-nullable-member',
    };
    final document = jsonDecode(
      File(
        '${locateSpec(Directory.current).path}/conformance/scenarios/operations.json',
      ).readAsStringSync(),
    ) as Map<String, Object?>;
    final subjects = {
      for (final raw in document['scenarios']! as List<Object?>)
        if ((raw! as Map<String, Object?>)['id']! as String case final id
            when id.startsWith('uri-'))
          id: (raw as Map<String, Object?>)['subject'],
    };
    expect(subjects.keys.toSet(), {...walked, ...serverOutOfScope});
    for (final id in serverOutOfScope) {
      expect(subjects[id], 'server', reason: id);
    }
    for (final id in walked) {
      expect(subjects[id], isNot('server'), reason: id);
    }
  });

  test('C32 operations.json role scenarios are walked on the session server', () {
    const walked = {
      'empty-roles-denies-all',
      'empty-roles-unauthenticated',
      'operation-role-override-forbidden',
      'operation-role-override-allowed',
      'zero-role-principal-calls-null-roles-operation',
    };
    final document = jsonDecode(
      File(
        '${locateSpec(Directory.current).path}/conformance/scenarios/operations.json',
      ).readAsStringSync(),
    ) as Map<String, Object?>;
    final ids = {
      for (final raw in document['scenarios']! as List<Object?>)
        (raw! as Map<String, Object?>)['id']! as String,
    };
    expect(ids, containsAll(walked));
  });

  test('rest-empty-roles-denies-all is a REST server subject (no REST stack here)', () {
    final document = jsonDecode(
      File(
        '${locateSpec(Directory.current).path}/conformance/scenarios/rest.json',
      ).readAsStringSync(),
    ) as Map<String, Object?>;
    final scenario = (document['scenarios']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .singleWhere((s) => s['id'] == 'rest-empty-roles-denies-all');
    expect(scenario['subject'], 'server');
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

  // OT-SES-005, OT-SES-944 and OT-SES-224: an option outside its bounds is refused when the server is built, before it serves.
  // `max-sessions-unset-refused`: `maxSessions` is a required parameter of `SessionOptions`, so a construction without it does
  // not compile; there is no program to run for that scenario.
  for (final bad in [0, -1]) {
    test('max-sessions-below-one-refused ($bad)', () {
      expect(
        () => SessionHarness.create(maxSessions: bad),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'maxSessions'),
        ),
      );
    });
  }

  for (final (id, deadline) in [
    ('terminal-write-deadline-zero-refused', Duration.zero),
    (
      'terminal-write-deadline-negative-refused',
      const Duration(milliseconds: -1),
    ),
    (
      'terminal-write-deadline-above-30-seconds-refused',
      const Duration(milliseconds: 30001),
    ),
  ]) {
    test(id, () {
      expect(
        () => SessionHarness.create(terminalWriteDeadline: deadline),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            'terminalWriteDeadline',
          ),
        ),
      );
    });
  }

  // `terminal-write-deadline-at-30-seconds-accepted` is walked in server_deadlines_test.dart: the ceiling is a deadline that works.

  for (final (id, lifetime) in [
    (
      'maximum-credential-lifetime-below-30-seconds-refused',
      const Duration(milliseconds: 29999),
    ),
    (
      'maximum-credential-lifetime-above-24-hours-refused',
      const Duration(hours: 24, microseconds: 1),
    ),
  ]) {
    test(id, () {
      expect(
        () => SessionHarness.create(maximumCredentialLifetime: lifetime),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            'maximumCredentialLifetime',
          ),
        ),
      );
    });
  }

  test('maximum-credential-lifetime accepts 30 seconds and 24 hours, the two ends of its range', () {
    for (final lifetime in [
      const Duration(seconds: 30),
      const Duration(hours: 24),
    ]) {
      expect(
        SessionOptions(
          maxSessions: 1,
          maximumCredentialLifetime: lifetime,
        ).validate,
        returnsNormally,
      );
    }
  });

  for (final transport in SessionTransportKind.values) {
    group('OT-SES-227 and OT-SES-261 on ${transport.name}', () {
      test('handshake-validation-deadline-expires', () async {
        final validator = StallingValidator('member');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('member');
        expect((await harness.readControl())?.type, FrameType.hello);
        await validator.started.future;
        harness.time.advance(const Duration(milliseconds: 9999));
        await pump();
        expect(harness.server.closeCode, isNull, reason: 'closed before 10 s');
        harness.time.advance(const Duration(milliseconds: 1));
        await _expectInternalErrorOnly(harness);
        validator.release();
        await pump();
        expect(harness.server.principal, isNull);
        expect(harness.server.isReady, isFalse);
        expect(await harness.readControl(), isNull, reason: 'late result');
      });

      test('handshake-validation-deadline-is-the-handshake-budget', () async {
        final validator = StallingValidator('member');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        expect((await harness.readControl())?.type, FrameType.hello);
        harness.time.advance(const Duration(milliseconds: 4000));
        await harness.writeAuthenticate('member');
        await validator.started.future;
        harness.time.advance(const Duration(milliseconds: 5999));
        await pump();
        expect(harness.server.closeCode, isNull, reason: 'closed before 10 s');
        harness.time.advance(const Duration(milliseconds: 1));
        await _expectInternalErrorOnly(harness);
        validator.release(error: StateError('late failure'));
        await pump();
        expect(harness.server.principal, isNull);
      });

      test('handshake-validation-returns-near-the-deadline-accepted', () async {
        final validator = StallingValidator('member');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('member');
        expect((await harness.readControl())?.type, FrameType.hello);
        await validator.started.future;
        harness.time.advance(const Duration(milliseconds: 9900));
        await pump();
        expect(harness.server.closeCode, isNull);
        validator.release();
        expect((await harness.readControl())?.type, FrameType.authenticated);
        expect(harness.server.closeCode, isNull);
        expect(harness.server.principal, isNotNull);
      });

      test('handshake-validation-returns-near-the-deadline-refused', () async {
        final validator = StallingValidator('refused');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('refused');
        expect((await harness.readControl())?.type, FrameType.hello);
        await validator.started.future;
        harness.time.advance(const Duration(milliseconds: 9900));
        await pump();
        expect(harness.server.closeCode, isNull);
        validator.release();
        final problem = await harness.readControl();
        expect(problem?.type, FrameType.problem);
        expect(harness.readProblem(problem!).status, 401);
        await harness.waitClosed(SessionCloseCode.unauthenticated);
      });

      test(
        'stream-after-authenticated-is-served-when-the-write-completes-late',
        () async {
          late final HoldingControlSession held;
          final harness = SessionHarness.create(
            transport: transport,
            wrapServer: (server) => held = HoldingControlSession(
              server,
              FrameType.authenticated,
              deliverAtOnce: true,
            ),
          );
          harness.server.start();
          addTearDown(harness.dispose);
          addTearDown(held.release);
          await harness.writeHello();
          expect((await harness.readControl())?.type, FrameType.hello);
          await harness.writeAuthenticate('member');
          expect((await harness.readControl())?.type, FrameType.authenticated);
          // The transport accepted the frame and reports the write complete only later.
          await held.entered.timeout(const Duration(seconds: 2));
          expect(harness.server.isReady, isTrue);
          final get = await harness.openGet();
          expect((await harness.readStream(get))?.type, FrameType.message);
          expect(harness.handler.entered.isCompleted, isTrue);
          held.release();
          await pump();
          expect(harness.server.closeCode, isNull);
        },
      );

      test('handshake-validation-throw-closes', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: ThrowingValidator(),
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('member');
        expect((await harness.readControl())?.type, FrameType.hello);
        await _expectInternalErrorOnly(harness);
        expect(harness.server.principal, isNull);
        expect(harness.server.isReady, isFalse);
      });

      test('refresh-validation-deadline-expires', () async {
        final validator = StallingValidator('member-renewed');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final principal = harness.server.principal;
        final expiry = harness.server.expiry;
        harness.time.advance(const Duration(milliseconds: 150000));
        await harness.writeRefresh('member-renewed');
        await validator.started.future;
        harness.time.advance(const Duration(milliseconds: 9999));
        await pump();
        expect(harness.server.closeCode, isNull, reason: 'closed before 10 s');
        harness.time.advance(const Duration(milliseconds: 1));
        await _expectInternalErrorOnly(harness);
        validator.release();
        await pump();
        expect(harness.server.principal, same(principal));
        expect(harness.server.expiry, expiry);
        expect(await harness.readControl(), isNull, reason: 'REFRESHED');
      });

      test('refresh-validation-throw-closes', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: _ThrowOnRefresh(),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final principal = harness.server.principal;
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await _expectInternalErrorOnly(harness);
        expect(harness.server.principal, same(principal));
      });

      test('refresh-policy-throw-closes', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          policy: _ThrowingPolicy(),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final principal = harness.server.principal;
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await _expectInternalErrorOnly(harness);
        expect(harness.server.principal, same(principal));
      });

      test('refresh-validation-refusal-keeps-session', () async {
        final harness = SessionHarness.startReady(transport: transport);
        addTearDown(harness.dispose);
        await harness.handshake();
        final principal = harness.server.principal;
        harness.time.advance(const Duration(milliseconds: 150000));
        await harness.writeRefresh('refused');
        final refusal = await harness.readControl();
        expect(refusal?.type, FrameType.problem);
        final body = harness.readProblem(refusal!);
        expect(body.status, 401);
        expect(body.title, 'unauthenticated');
        expect(harness.server.closeCode, isNull, reason: 'session closed');
        expect(harness.server.principal, same(principal));
        harness.handler.itemText = 'unchanged';
        final stream = await harness.openGet();
        await harness.writeEnd(stream);
        final message = await harness.readStream(stream);
        expect(message?.type, FrameType.message);
        expect((await harness.readStream(stream))?.type, FrameType.end);
      });

      // A validator or a policy that blocks its caller cannot be interrupted on one isolate, but
      // its result arrives after the deadline and is discarded. The clock moves inside the call;
      // the due timer is a macrotask that has not run yet (`invoke: false`), as on a real clock.
      test('a validator that returns after the handshake deadline', () async {
        late final SessionHarness harness;
        harness = SessionHarness.startReady(
          transport: transport,
          validator: _CallbackValidator((token, now) {
            harness.time.advance(const Duration(seconds: 10), invoke: false);
            return FixtureValidator().validate(token, now);
          }),
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('member');
        expect((await harness.readControl())?.type, FrameType.hello);
        await _expectInternalErrorOnly(harness);
        expect(harness.server.principal, isNull);
        expect(harness.server.expiry, isNull);
        expect(harness.server.isReady, isFalse);
      });

      test('a validator that returns after the refresh deadline', () async {
        late final SessionHarness harness;
        harness = SessionHarness.startReady(
          transport: transport,
          validator: _CallbackValidator((token, now) {
            if (token == 'member-renewed') {
              harness.time.advance(const Duration(seconds: 10), invoke: false);
            }
            return FixtureValidator().validate(token, now);
          }),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final principal = harness.server.principal;
        final expiry = harness.server.expiry;
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await _expectInternalErrorOnly(harness);
        expect(harness.server.principal, same(principal));
        expect(harness.server.expiry, expiry);
      });

      for (final accepts in [true, false]) {
        test('a policy that returns $accepts after the deadline', () async {
          late final SessionHarness harness;
          harness = SessionHarness.startReady(
            transport: transport,
            policy: _CallbackPolicy(() {
              harness.time.advance(const Duration(seconds: 10));
              return accepts;
            }),
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final principal = harness.server.principal;
          final expiry = harness.server.expiry;
          harness.time.advance(const Duration(seconds: 150));
          await harness.writeRefresh('member-renewed');
          await _expectInternalErrorOnly(harness);
          expect(harness.server.principal, same(principal));
          expect(harness.server.expiry, expiry);
        });
      }

      test(
        'an async policy that answers true inside the deadline refreshes',
        () async {
          late final SessionHarness harness;
          harness = SessionHarness.startReady(
            transport: transport,
            policy: _AsyncPolicy(() async {
              harness.time.advance(const Duration(seconds: 9), invoke: false);
              return true;
            }),
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          harness.time.advance(const Duration(seconds: 150));
          await harness.writeRefresh('member-renewed');
          expect((await harness.readControl())?.type, FrameType.refreshed);
          expect(harness.server.closeCode, isNull);
        },
      );

      test('an async policy that answers false refuses forbidden', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          policy: _AsyncPolicy(() async => false),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        final problem = await harness.readControl();
        expect(problem?.type, FrameType.problem);
        expect(harness.server.closeCode, isNull);
      });

      test('a policy that has not answered when the shared deadline passes closes internal-error', () async {
        final answer = Completer<bool>();
        final asked = Completer<void>();
        late final SessionHarness harness;
        harness = SessionHarness.startReady(
          transport: transport,
          validator: _CallbackValidator((token, now) {
            // The validation uses 6 s of the 10 s deadline of OT-SES-261.
            if (token == 'member-renewed') {
              harness.time.advance(const Duration(seconds: 6), invoke: false);
            }
            return FixtureValidator().validate(token, now);
          }),
          policy: _AsyncPolicy(() {
            asked.complete();
            return answer.future;
          }),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final principal = harness.server.principal;
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await asked.future;
        harness.time.advance(const Duration(milliseconds: 3999));
        await pump();
        expect(harness.server.closeCode, isNull, reason: 'closed before 10 s');
        harness.time.advance(const Duration(milliseconds: 1));
        await _expectInternalErrorOnly(harness);
        answer.complete(true);
        await pump();
        expect(harness.server.principal, same(principal));
      });

      test('a policy future that fails closes internal-error and reaches onHostFault only', () async {
        final faults = <Object>[];
        final harness = SessionHarness.startReady(
          transport: transport,
          policy: _AsyncPolicy(
            () => Future<bool>.error(StateError('policy secret')),
          ),
          onHostFault: (error, _) => faults.add(error),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await _expectInternalErrorOnly(harness);
        expect(faults, [isA<StateError>()]);
      });

      test('a validator that throws at refresh reaches onHostFault', () async {
        final faults = <Object>[];
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: _ThrowOnRefresh(),
          onHostFault: (error, _) => faults.add(error),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await _expectInternalErrorOnly(harness);
        expect(faults, [isA<StateError>()]);
      });

      test('a failing onHostFault does not keep a refresh fault from closing internal-error (issue 36)', () async {
        final uncaught = <Object>[];
        await runZonedGuarded(() async {
          final harness = SessionHarness.startReady(
            transport: transport,
            validator: _ThrowOnRefresh(),
            onHostFault: (error, _) =>
                throw const FormatException('the log failed'),
          );
          await harness.handshake();
          harness.time.advance(const Duration(seconds: 150));
          await harness.writeRefresh('member-renewed');
          await _expectInternalErrorOnly(harness);
          await pump();
          await expectLater(
            harness.server.dispose(),
            throwsA(isA<FormatException>()),
          );
        }, (error, _) => uncaught.add(error));
        expect(uncaught, [
          isA<FormatException>(),
        ], reason: 'raised, not swallowed');
      });

      test('a validator that fails after the deadline won reaches onHostFault, not an uncaught error (issue 36)', () async {
        final late = Completer<CredentialValidation>();
        final faults = <Object>[];
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: _CallbackValidator((token, now) {
            if (token == 'member') {
              return FixtureValidator().validate(token, now);
            }
            return late.future;
          }),
          onHostFault: (error, _) => faults.add(error),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await pump();
        harness.time.advance(const Duration(seconds: 10));
        await _expectInternalErrorOnly(harness);
        late.completeError(StateError('late'));
        await pump();
        expect(faults, [isA<StateError>()]);
        expect(harness.server.closeCode, SessionCloseCode.internalError);
      });

      for (final sync in [true, false]) {
        final how = sync ? 'throws' : 'fails with';
        test('a validator that $how SessionCancelled at handshake', () async {
          final harness = SessionHarness.startReady(
            transport: transport,
            validator: _CallbackValidator(
              (token, now) => sync
                  ? throw const SessionCancelled()
                  : Future<CredentialValidation>.error(
                      const SessionCancelled(),
                    ),
            ),
          );
          addTearDown(harness.dispose);
          await harness.writeHello();
          await harness.writeAuthenticate('member');
          expect((await harness.readControl())?.type, FrameType.hello);
          await _expectInternalErrorOnly(harness);
          expect(harness.server.isReady, isFalse);
        });

        test('a validator that $how SessionCancelled at refresh', () async {
          final inner = FixtureValidator();
          final harness = SessionHarness.startReady(
            transport: transport,
            validator: _CallbackValidator((token, now) {
              if (token == 'member') {
                return inner.validate(token, now);
              }
              return sync
                  ? throw const SessionCancelled()
                  : Future<CredentialValidation>.error(
                      const SessionCancelled(),
                    );
            }),
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final principal = harness.server.principal;
          harness.time.advance(const Duration(seconds: 150));
          await harness.writeRefresh('member-renewed');
          await _expectInternalErrorOnly(harness);
          expect(harness.server.principal, same(principal));
        });
      }

      test('the session closing during a stalled validation (pin)', () async {
        final validator = StallingValidator('member');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('member');
        expect((await harness.readControl())?.type, FrameType.hello);
        await validator.started.future;
        await harness.duplex.client.sendDatagram(Uint8List(1));
        await harness.waitClosed(SessionCloseCode.protocolViolation);
        harness.time.advance(const Duration(seconds: 10));
        await pump();
        expect(harness.server.closeCode, SessionCloseCode.protocolViolation);
        expect(await harness.readControl(), isNull);
      });

      test('a drain during a stalled refresh validation (pin)', () async {
        final validator = StallingValidator('member-renewed');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-renewed');
        await validator.started.future;
        unawaited(harness.server.drain());
        await harness.waitClosed(SessionCloseCode.goingAway);
        harness.time.advance(const Duration(seconds: 10));
        await pump();
        expect(harness.server.closeCode, SessionCloseCode.goingAway);
      });

      test('the peer closing during a stalled validation (pin)', () async {
        final validator = StallingValidator('member');
        final harness = SessionHarness.startReady(
          transport: transport,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate('member');
        expect((await harness.readControl())?.type, FrameType.hello);
        await validator.started.future;
        await harness.duplex.client.close(SessionCloseCode.done);
        harness.time.advance(const Duration(seconds: 10));
        await pump();
        expect(harness.duplex.server.closeCode, SessionCloseCode.done);
        expect(harness.server.principal, isNull);
      });
    });
  }

  test('refreshValidationDeadline above 30 seconds is refused at construction (pin)', () {
    expect(
      () => SessionServer(
        transport: MemoryDuplexPair().server,
        options: SessionOptions(
          maxSessions: 1,
          refreshValidationDeadline: const Duration(milliseconds: 30001),
        ),
        validator: FixtureValidator(),
        catalog: DeskCatalog(),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.name,
          'name',
          'refreshValidationDeadline',
        ),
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

  test('OT-SES-259 the demote PROBLEM is unread until the cancelled handler returns', () async {
    final hold = Completer<void>();
    final handler = _RecordOpenHandler(
      boardId: _laterBoardId,
      boardTitle: 'Later',
    )..holdReturn = hold;
    final harness = SessionHarness.startReady(handler: handler);
    addTearDown(() {
      if (!hold.isCompleted) {
        hold.complete();
      }
    });
    addTearDown(harness.dispose);
    await harness.handshake();
    final live = await harness.openOperation('v1/boards/open/{id}', [
      OpenParameter('id', UuidSlotValue(_laterBoardId)),
    ]);
    expect((await harness.readStream(live))?.type, FrameType.message);
    harness.time.advance(const Duration(seconds: 150));
    await harness.writeRefresh('member-demoted');
    expect((await harness.readControl())?.type, FrameType.refreshed);
    var arrived = false;
    final pending = live.read()..then<void>((_) => arrived = true);
    await handler.cancelled.future.timeout(const Duration(seconds: 2));
    await _spinUntil(() => harness.time.pendingTimers >= 1);
    for (var i = 0; i < 10; i++) {
      await pump();
    }
    expect(arrived, isFalse, reason: 'a frame before the handler returned');
    hold.complete();
    final raw = await pending.timeout(const Duration(seconds: 2));
    final frame = FrameCodec.tryRead(
      raw!,
      harness.duplex.client.transport,
      SessionLimits.messagePayload,
    ).frame!;
    expect(frame.type, FrameType.problem);
    final body = harness.readProblem(frame);
    expect(body.status, 403);
    expect(body.title, 'forbidden');
    expect(await live.read(), isNull, reason: 'one PROBLEM, then FIN');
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
  // Every miss is reported at once, so one run names each unclassified id.
  expect(
    inSlice.intersection(laterSlice),
    isEmpty,
    reason: '$file: a scenario is classified as walked and as later',
  );
  expect([
    for (final id in ids)
      if (!inSlice.contains(id) && !laterSlice.contains(id))
        '$file::$id is not classified for this slice',
    for (final id in inSlice)
      if (!ids.contains(id)) '$file is missing in-slice id $id',
    for (final id in laterSlice)
      if (!ids.contains(id)) '$file is missing later-slice id $id',
  ], isEmpty);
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

/// The close of OT-SES-227 and OT-SES-261: `internal-error`, the code name only, and no frame on
/// the control stream (no `PROBLEM`, no `AUTHENTICATED`, no `REFRESHED`).
Future<void> _expectInternalErrorOnly(SessionHarness harness) async {
  await harness.waitClosed(SessionCloseCode.internalError);
  expect(harness.duplex.server.closeCode?.reason, 'internal-error');
  expect(await harness.readControl(), isNull, reason: 'a frame before close');
}

/// A validator that accepts the handshake token and throws for every later one.
final class _ThrowOnRefresh implements CredentialValidator {
  final FixtureValidator _inner = FixtureValidator();

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) {
    if (token == 'member') {
      return _inner.validate(token, now);
    }
    throw StateError('validator failed');
  }
}

/// A validator that runs [_validate] for every token.
final class _CallbackValidator implements CredentialValidator {
  _CallbackValidator(this._validate);

  final Future<CredentialValidation> Function(String? token, DateTime now)
  _validate;

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) =>
      _validate(token, now);
}

/// A refresh policy that answers with [_judge].
final class _CallbackPolicy implements RefreshPolicy {
  _CallbackPolicy(this._judge);

  final bool Function() _judge;

  @override
  bool accept(SessionPrincipal previous, SessionPrincipal incoming) => _judge();
}

/// A refresh policy whose answer is the future [_judge] returns.
final class _AsyncPolicy implements RefreshPolicy {
  _AsyncPolicy(this._judge);

  final Future<bool> Function() _judge;

  @override
  Future<bool> accept(SessionPrincipal previous, SessionPrincipal incoming) =>
      _judge();
}

/// A refresh policy that throws.
final class _ThrowingPolicy implements RefreshPolicy {
  @override
  bool accept(SessionPrincipal previous, SessionPrincipal incoming) =>
      throw StateError('policy failed');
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

  /// Completes when a call is cancelled.
  final Completer<void> cancelled = Completer<void>();

  /// When set, a cancelled call returns only after it completes.
  Completer<void>? holdReturn;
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
    if (!cancelled.isCompleted) {
      cancelled.complete();
    }
    await holdReturn?.future;
    if (!returned.isCompleted) {
      returned.complete();
    }
  }
}
