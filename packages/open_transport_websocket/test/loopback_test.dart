// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Against the OpenTransport.NET WebSocket host (`MapOpenTransportWebSocket`), started by this test on
// loopback port 0 from test/host. Skips unless OPENTRANSPORT_NET names a checkout of OpenTransport.NET;
// with it set, a missing dotnet, a bad checkout or a failed build fails.
@TestOn('vm')
@Tags(['live'])
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'support/host.dart';

const _codec = SessionCodecKind.messagePack;
final _itemId = UuidValue.fromString('0b9e3f2a-4c1d-4e8f-9a7b-1c2d3e4f5a6b');

/// "desk" as a MessagePack fixstr: what the host's handler answers.
final Uint8List _desk = Uint8List.fromList([0xA4, 0x64, 0x65, 0x73, 0x6B]);

Future<String> _member(bool forceRefresh) async => 'member';

/// "welcome" as a MessagePack fixstr: what the host answers to the anonymous operation.
final Uint8List _welcome = Uint8List.fromList([
  0xA7,
  0x77,
  0x65,
  0x6C,
  0x63,
  0x6F,
  0x6D,
  0x65,
]);

/// Connects to [url] and completes `HELLO` and `AUTHENTICATE`. A null [tokens] is an anonymous session.
Future<(DuplexSession, SessionClient)> _connect(
  Uri url, {
  AccessTokenProvider? tokens = _member,
}) async {
  final duplex = await connectWebSocketSession(url: url, codec: _codec);
  final client = SessionClient(
    transport: duplex,
    options: SessionClientOptions(
      catalogVersion: '2.1',
      enableAutoRefresh: false,
    ),
    tokens: tokens,
  );
  await client.handshake();
  expect(duplex.closeCode, isNull);
  expect(client.lifetime, isNotNull);
  return (duplex, client);
}

/// Opens `v1/items/get/{id}` and reads its `MESSAGE` and `END`.
Future<void> _unary(SessionClient client) async {
  final stream = await client.openCall(
    Open('v1/items/get/{id}', [OpenParameter('id', UuidSlotValue(_itemId))]),
  );
  final message = await SessionFrames.read(
    stream,
    SessionTransportKind.webSocket,
  );
  expect(message.frame?.type, FrameType.message);
  expect(message.frame!.payload, _desk);
  final end = await SessionFrames.read(stream, SessionTransportKind.webSocket);
  expect(end.frame?.type, FrameType.end);
  expect(await stream.read(), isNull);
}

Future<void> _close(DuplexSession duplex, SessionClient client) async {
  await client.dispose();
  await duplex.close(SessionCloseCode.done);
}

void main() {
  test(
    'the handshake and one unary call against the C# host, then close done',
    () async {
      final host = await LoopbackHost.start(maxSessions: 4, pingSeconds: 15);
      try {
        final (duplex, client) = await _connect(host.url);
        await _unary(client);
        await _unary(client);
        await _close(duplex, client);
        expect(await host.nextLine(), 'closed done');
      } finally {
        await host.stop();
      }
    },
    skip: loopbackSkip(),
  );

  test(
    'a path that is not /<mount>-ws is refused 404 (OT-SES-001, OT-SES-005)',
    () async {
      final host = await LoopbackHost.start(maxSessions: 4, pingSeconds: 15);
      try {
        await expectLater(
          connectWebSocketSession(
            url: host.url.replace(path: '/nowhere-ws'),
            codec: _codec,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', 404)
                .having((e) => e.refusal, 'refusal', WebSocketRefusal.path),
          ),
        );
      } finally {
        await host.stop();
      }
    },
    skip: loopbackSkip(),
  );

  test('an upgrade over the session cap is refused 503 (OT-SES-005)', () async {
    final host = await LoopbackHost.start(maxSessions: 1, pingSeconds: 15);
    try {
      final (duplex, client) = await _connect(host.url);
      await expectLater(
        connectWebSocketSession(url: host.url, codec: _codec),
        throwsA(
          isA<WebSocketConnectException>()
              .having((e) => e.status, 'status', 503)
              .having(
                (e) => e.refusal,
                'refusal',
                WebSocketRefusal.unavailable,
              ),
        ),
      );
      await _unary(client);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('two clients talk to two hosts at once (section G, AC4)', () async {
    final hosts = await Future.wait([
      LoopbackHost.start(maxSessions: 1, pingSeconds: 15),
      LoopbackHost.start(maxSessions: 1, pingSeconds: 15),
    ]);
    try {
      expect(hosts[0].url, isNot(hosts[1].url));
      final sessions = await Future.wait([
        _connect(hosts[0].url),
        _connect(hosts[1].url),
      ]);
      await Future.wait([
        for (final (_, client) in sessions)
          for (var i = 0; i < 3; i++) _unary(client),
      ]);
      for (final (duplex, client) in sessions) {
        await _close(duplex, client);
      }
      expect(await hosts[0].nextLine(), 'closed done');
      expect(await hosts[1].nextLine(), 'closed done');
    } finally {
      await Future.wait([for (final host in hosts) host.stop()]);
    }
  }, skip: loopbackSkip());

  test(
    'the server pings keep an idle session past 30 s of silence (OT-SES-940)',
    () async {
      final host = await LoopbackHost.start(maxSessions: 1, pingSeconds: 1);
      try {
        final (duplex, client) = await _connect(host.url);
        // Longer than the 30 s silence close of both sides: only the host's pings, answered with
        // pongs, cross the connection meanwhile.
        await Future<void>.delayed(const Duration(seconds: 35));
        expect(duplex.closeCode, isNull);
        await _unary(client);
        await _close(duplex, client);
        expect(await host.nextLine(), 'closed done');
      } finally {
        await host.stop();
      }
    },
    skip: loopbackSkip(),
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('an anonymous session: a null token, a 401 on one stream, the anonymous operation after it (OT-SES-226)', () async {
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      allowAnonymous: true,
    );
    try {
      final (duplex, client) = await _connect(host.url, tokens: null);
      // The host reports the remaining time of the one-hour cap, a few microseconds under it.
      expect(
        client.lifetime,
        allOf(
          greaterThanOrEqualTo(const Duration(minutes: 59, seconds: 59)),
          lessThanOrEqualTo(const Duration(hours: 1)),
        ),
      );

      final refused = await client.openCall(
        Open('v1/items/get/{id}', [
          OpenParameter('id', UuidSlotValue(_itemId)),
        ]),
      );
      final problem = await SessionFrames.read(
        refused,
        SessionTransportKind.webSocket,
      );
      expect(problem.frame?.type, FrameType.problem);
      final body = ProtocolCodec.readProblem(
        _codec,
        problem.frame!.payload,
      ).value!;
      expect(body.status, 401);
      expect(body.title, 'unauthenticated');
      expect(duplex.closeCode, isNull);

      final allowed = await client.openCall(
        const Open('v1/public/welcome', []),
      );
      final message = await SessionFrames.read(
        allowed,
        SessionTransportKind.webSocket,
      );
      expect(message.frame?.type, FrameType.message);
      expect(message.frame!.payload, _welcome);
      expect(
        (await SessionFrames.read(
          allowed,
          SessionTransportKind.webSocket,
        )).frame?.type,
        FrameType.end,
      );

      await expectLater(client.refreshAuthentication(), throwsStateError);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('a refused refresh is a PROBLEM that keeps the session and its lifetime (OT-SES-255)', () async {
    final host = await LoopbackHost.start(maxSessions: 1, pingSeconds: 15);
    try {
      final tokens = ['member', 'refused'].iterator;
      final (duplex, client) = await _connect(
        host.url,
        tokens: (_) async => tokens.moveNext() ? tokens.current : 'refused',
      );
      final lifetime = client.lifetime;
      final refreshed = <Duration>[];
      final failed = <Problem>[];
      client
        ..onAuthenticationRefreshed(refreshed.add)
        ..onAuthenticationRefreshFailed(failed.add);
      await expectLater(
        client.refreshAuthentication(),
        throwsA(
          isA<AuthenticationRefreshFailed>().having(
            (e) => e.problem?.status,
            'status',
            401,
          ),
        ),
      );
      expect(failed.single.title, 'unauthenticated');
      expect(refreshed, isEmpty);
      expect(client.lifetime, lifetime);
      expect(duplex.closeCode, isNull);
      await _unary(client);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('a validator that never returns closes internal-error at the refresh deadline and changes nothing (OT-SES-261)', () async {
    const deadlineSeconds = 1;
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      refreshValidationSeconds: deadlineSeconds,
    );
    try {
      final tokens = ['member', 'stall'].iterator;
      final (duplex, client) = await _connect(
        host.url,
        tokens: (_) async => tokens.moveNext() ? tokens.current : 'stall',
      );
      final lifetime = client.lifetime;
      final refreshed = <Duration>[];
      final failed = <Problem>[];
      client
        ..onAuthenticationRefreshed(refreshed.add)
        ..onAuthenticationRefreshFailed(failed.add);
      final elapsed = Stopwatch()..start();
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
      expect(
        elapsed.elapsed,
        greaterThanOrEqualTo(const Duration(seconds: deadlineSeconds)),
        reason: 'the server waits for the deadline before it closes',
      );
      expect(
        elapsed.elapsed,
        lessThan(const Duration(seconds: 10)),
        reason: 'the 1 s deadline was applied, not the 10 s default',
      );
      expect(duplex.closeCode, SessionCloseCode.internalError);
      expect(duplex.closeCode?.reason, 'internal-error');
      expect(client.lifetime, lifetime);
      expect(refreshed, isEmpty);
      expect(
        failed,
        isEmpty,
        reason: 'no control PROBLEM follows (OT-SES-261)',
      );
      expect(await host.nextLine(), 'closed internal-error');
      await client.dispose();
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());
}
