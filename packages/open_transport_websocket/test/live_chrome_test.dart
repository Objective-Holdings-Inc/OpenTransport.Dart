@TestOn('chrome')
@Tags(['live', 'chrome'])
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';
import 'package:web/web.dart' as web;

final _itemId = UuidValue.fromString('0b9e3f2a-4c1d-4e8f-9a7b-1c2d3e4f5a6b');

/// "desk" as a MessagePack fixstr: what the host's handler answers.
final Uint8List _desk = Uint8List.fromList([0xA4, 0x64, 0x65, 0x73, 0x6B]);

Future<String> _member(bool forceRefresh) async => 'member';

void main() {
  test(
    'HELLO, AUTHENTICATE, and one unary call against MapOpenTransportWebSocket in Chrome',
    () async {
      final baseAddress = await _start();
      if (baseAddress == null) {
        return;
      }
      final url = BaseAddress.resolve(configured: baseAddress);
      final transport = await connectWebSocketSession(
        url: url,
        codec: SessionCodecKind.messagePack,
      );
      final client = SessionClient(
        transport: transport,
        options: SessionClientOptions(
          catalogVersion: '2.1',
          enableAutoRefresh: false,
        ),
        tokens: _member,
      );
      try {
        await client.handshake();
        expect(transport.closeCode, isNull);
        expect(client.lifetime, isNotNull);

        final stream = await client.openCall(
          Open('v1/items/get/{id}', [
            OpenParameter('id', UuidSlotValue(_itemId)),
          ]),
        );
        final message = await SessionFrames.read(
          stream,
          SessionTransportKind.webSocket,
        );
        expect(message.frame?.type, FrameType.message);
        expect(message.frame?.payload, _desk);
        final end = await SessionFrames.read(
          stream,
          SessionTransportKind.webSocket,
        );
        expect(end.frame?.type, FrameType.end);
        expect(await stream.read(), isNull);
      } finally {
        await client.dispose();
        await transport.close(SessionCloseCode.done);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Future<String?> _start() async {
  final channel = spawnHybridUri(
    'support/live_browser_ws_host.dart',
    message: web.window.location.origin,
  );
  final replies = StreamIterator<Object?>(channel.stream);
  if (!await replies.moveNext()) {
    await replies.cancel();
    await channel.sink.close();
    fail('the live host channel closed before replying');
  }
  final reply = replies.current! as Map<Object?, Object?>;
  final skip = reply['skip'];
  if (skip is String) {
    markTestSkipped(skip);
    await replies.cancel();
    await channel.sink.close();
    return null;
  }
  final error = reply['error'];
  if (error is String) {
    await replies.cancel();
    await channel.sink.close();
    fail('the live host did not start: $error');
  }
  addTearDown(() async {
    channel.sink.add('stop');
    try {
      expect(await replies.moveNext(), isTrue);
      final end = replies.current! as Map<Object?, Object?>;
      expect(end['error'], isNull);
      expect(end['exitCode'], 0, reason: '${end['errors']}');
      expect(end['closed'], ['closed done']);
    } finally {
      await replies.cancel();
      await channel.sink.close();
    }
  });
  return reply['baseAddress']! as String;
}
