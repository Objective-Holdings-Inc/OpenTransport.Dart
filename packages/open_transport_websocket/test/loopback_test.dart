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

/// Connects to [url] and completes `HELLO` and `AUTHENTICATE`.
Future<(DuplexSession, SessionClient)> _connect(Uri url) async {
  final duplex = await connectWebSocketSession(url: url, codec: _codec);
  final client = SessionClient(
    transport: duplex,
    options: SessionClientOptions(
      catalogVersion: '2.1',
      enableAutoRefresh: false,
    ),
    tokens: (_) async => 'member',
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
}
