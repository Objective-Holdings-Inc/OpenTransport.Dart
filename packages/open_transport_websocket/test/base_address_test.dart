// Section G (issue 17): the WebSocket connector requires an injected base Uri, refuses port 0,
// uses the injected Uri verbatim, and runs two in-process clients against two injected port-0
// hosts at once with no port clash.
//
// Run via the injected-base-address harness (starts the port-0 hosts outside `packages/` and
// injects `OT_WS_TEST_HOST_A` and `OT_WS_TEST_HOST_B`):
//   dart Scripts/ws_base_address_harness.dart
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

import 'support/browser_ws_host.dart' as browser_ws_host;

const String _hostAEnv = 'OT_WS_TEST_HOST_A';
const String _hostBEnv = 'OT_WS_TEST_HOST_B';

String _requiredHostEnv(String name) {
  final value = Platform.environment[name];
  if (value == null || value.trim().isEmpty) {
    fail(
      '$name is not set. Run this suite via the injected-base-address harness:\n'
      '  dart Scripts/ws_base_address_harness.dart',
    );
  }
  return value;
}

Uri _controlUri(Uri wsUrl, String path) =>
    wsUrl.replace(scheme: wsUrl.scheme == 'wss' ? 'https' : 'http', path: path);

Future<void> _resetHost(Uri wsUrl) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(_controlUri(wsUrl, '/__reset'));
    final response = await request.close();
    expect(
      response.statusCode,
      HttpStatus.noContent,
      reason: 'host reset at $wsUrl failed',
    );
    await response.drain<void>();
  } finally {
    client.close();
  }
}

Future<Map<String, Object?>> _readObservations(Uri wsUrl) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(_controlUri(wsUrl, '/__observations'));
    final response = await request.close();
    expect(
      response.statusCode,
      HttpStatus.ok,
      reason: 'host observations read at $wsUrl failed',
    );
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body) as Map<String, Object?>;
  } finally {
    client.close();
  }
}

void main() {
  late String rawHostA;
  late String rawHostB;
  late Uri hostA;
  late Uri hostB;

  setUp(() async {
    rawHostA = _requiredHostEnv(_hostAEnv);
    rawHostB = _requiredHostEnv(_hostBEnv);
    hostA = BaseAddress.resolve(environment: rawHostA);
    hostB = BaseAddress.resolve(configured: rawHostB);
    await Future.wait([_resetHost(hostA), _resetHost(hostB)]);
  });

  test(
    'port 0 in an injected ws string is refused before any socket is opened',
    () async {
      expect(
        () => BaseAddress.resolve(environment: 'ws://${hostA.host}:0/alpha-ws'),
        throwsA(isA<BaseAddressException>()),
      );
      expect(
        () => BaseAddress.resolve(configured: 'ws://${hostA.host}:0/alpha-ws'),
        throwsA(isA<BaseAddressException>()),
      );
      final observations = await _readObservations(hostA);
      expect(observations['paths'], isEmpty);
    },
  );

  test(
    'two in-process clients talk to two loopback hosts on port 0 at once',
    () async {
      expect(hostA.port, greaterThan(0));
      expect(hostB.port, greaterThan(0));
      expect(hostA.port, isNot(hostB.port));

      final urlA = BaseAddress.resolve(environment: rawHostA);
      final urlB = BaseAddress.resolve(configured: rawHostB);

      final sessions = await Future.wait([
        connectWebSocketSession(url: urlA, codec: SessionCodecKind.messagePack),
        connectWebSocketSession(url: urlB, codec: SessionCodecKind.messagePack),
      ]);
      final sessionA = sessions[0];
      final sessionB = sessions[1];
      try {
        await Future.wait([
          sessionA.control.write(
            FrameBytes.encode(
              SessionFrame(FrameType.message, Uint8List.fromList([1])),
            ),
          ),
          sessionB.control.write(
            FrameBytes.encode(
              SessionFrame(FrameType.message, Uint8List.fromList([2])),
            ),
          ),
        ]);

        final replies = await Future.wait([
          SessionFrames.read(sessionA.control, SessionTransportKind.webSocket),
          SessionFrames.read(sessionB.control, SessionTransportKind.webSocket),
        ]);
        expect(replies[0].frame?.type, FrameType.message);
        expect(replies[0].frame?.payload, [0xA1]);
        expect(replies[1].frame?.type, FrameType.message);
        expect(replies[1].frame?.payload, [0xB2]);

        final observations = await Future.wait([
          _readObservations(urlA),
          _readObservations(urlB),
        ]);
        expect(observations[0]['paths'], ['/alpha-ws']);
        expect(observations[1]['paths'], ['/beta-ws']);
        expect(observations[0]['protocols'], [ProtocolTokens.messagePack]);
        expect(observations[1]['protocols'], [ProtocolTokens.messagePack]);
        expect(observations[0]['origins'], [isNull]);
        expect(observations[1]['origins'], [isNull]);
      } finally {
        await Future.wait([
          sessionA.close(SessionCloseCode.done),
          sessionB.close(SessionCloseCode.done),
        ]);
      }
    },
  );

  test('browser_ws_host hybrid bridge injects OT_WS_TEST_BROWSER_HOST and reports observations', () async {
    final controller = StreamChannelController<Object?>();
    final hybridDone = browser_ws_host.hybridMain(controller.foreign, null);
    final iterator = StreamIterator<Object?>(controller.local.stream);
    addTearDown(() async {
      await iterator.cancel();
      await controller.local.sink.close();
      await hybridDone;
    });

    expect(await iterator.moveNext(), isTrue);
    final started = iterator.current! as Map<Object?, Object?>;
    expect(started['error'], isNull);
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
      controller.local.sink.add('stop');
    }

    expect(await iterator.moveNext(), isTrue);
    final report = iterator.current! as Map<Object?, Object?>;
    expect(report['paths'], ['/page-injected-ws']);
    expect(report['protocols'], [ProtocolTokens.messagePack]);
    expect(report['origins'], [isNull]);
  });

  test('ws:// HttpException on invalid proxy configuration does not echo credentials', () async {
    final hostA = BaseAddress.resolve(configured: _requiredHostEnv(_hostAEnv));
    const secret = 's3cr3tWsProxyPass';
    await HttpOverrides.runZoned(
      () => expectLater(
        connectWebSocketSession(
          url: hostA,
          codec: SessionCodecKind.messagePack,
        ),
        throwsA(
          isA<WebSocketConnectException>()
              .having((e) => e.status, 'status', isNull)
              .having((e) => e.refusal, 'refusal', isNull)
              .having((e) => e.message, 'message', 'the HTTP exchange failed')
              .having((e) => e.message, 'message', isNot(contains(secret)))
              .having(
                (e) => e.message,
                'message',
                isNot(contains('proxy.example')),
              )
              .having((e) => e.message, 'message', isNot(contains('PROXY'))),
        ),
      ),
      findProxyFromEnvironment: (_, _) => 'PROXY user:$secret@proxy.example',
    );
  });
}
