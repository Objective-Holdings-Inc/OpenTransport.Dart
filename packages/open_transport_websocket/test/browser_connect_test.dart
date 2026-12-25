// The real browser `WebSocket` under `connectWebSocketSession` (issue 66, section G / issue 17),
// in Chrome: proves both a refused/unresolvable connection and a live connection using a
// harness-injected base address bound on port 0.
//
// Run via the injected-base-address harness:
//   dart Scripts/ws_base_address_harness.dart --browser
@TestOn('browser')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';

void main() {
  test('a connection the browser cannot make is WebSocketConnectException with no status', () async {
    await expectLater(
      connectWebSocketSession(
        url: Uri.parse('wss://no-such-host.invalid/desk-ws'),
        codec: SessionCodecKind.messagePack,
        connectTimeout: const Duration(seconds: 20),
      ),
      throwsA(
        isA<WebSocketConnectException>().having(
          (e) => e.status,
          'status',
          isNull,
        ),
      ),
    );
  });

  test('connectWebSocketSession uses the host-injected ws Uri verbatim in the browser', () async {
    final channel = spawnHybridUri('support/browser_ws_host.dart');
    final iterator = StreamIterator<Object?>(channel.stream);
    addTearDown(() async {
      await iterator.cancel();
      await channel.sink.close();
    });
    expect(await iterator.moveNext(), isTrue);
    final started = iterator.current! as Map<Object?, Object?>;
    final error = started['error'];
    if (error is String) {
      fail(error);
    }
    final injected = BaseAddress.resolve(
      configured: started['baseAddress']! as String,
    );

    final session = await connectWebSocketSession(
      url: injected,
      codec: SessionCodecKind.messagePack,
    );
    try {
      await session.control.write(
        FrameBytes.encode(
          SessionFrame(FrameType.message, Uint8List.fromList([7])),
        ),
      );
      final reply = await SessionFrames.read(
        session.control,
        SessionTransportKind.webSocket,
      );
      expect(reply.frame?.type, FrameType.message);
      expect(reply.frame?.payload, [0x5A]);
    } finally {
      await session.close(SessionCloseCode.done);
      channel.sink.add('stop');
    }

    expect(await iterator.moveNext(), isTrue);
    final report = iterator.current! as Map<Object?, Object?>;
    expect(report['paths'], ['/page-injected-ws']);
    expect(report['protocols'], [ProtocolTokens.messagePack]);
    final origins = report['origins']! as List<Object?>;
    expect(origins, hasLength(1));
    expect(
      origins.single,
      isA<String>().having((s) => s, 'origin', isNotEmpty),
    );
  });
}
