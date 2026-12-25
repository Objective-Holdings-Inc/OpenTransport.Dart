@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';

import '../ws_base_address_harness.dart';

Future<Map<String, Object?>> _getObservations(Uri wsUrl) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      wsUrl.replace(scheme: 'http', path: '/__observations'),
    );
    final response = await request.close();
    expect(response.statusCode, HttpStatus.ok);
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body) as Map<String, Object?>;
  } finally {
    client.close();
  }
}

Future<void> _resetObservations(Uri wsUrl) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      wsUrl.replace(scheme: 'http', path: '/__reset'),
    );
    final response = await request.close();
    expect(response.statusCode, HttpStatus.noContent);
    await response.drain<void>();
  } finally {
    client.close();
  }
}

void main() {
  group('parseHarnessArgs', () {
    test('defaults to VM offline tests', () {
      expect(parseHarnessArgs(const []), ['test', '-x', 'live']);
    });

    test('supports --browser for dart2wasm browser_connect_test', () {
      expect(parseHarnessArgs(const ['--browser']), [
        'test',
        '-p',
        'chrome',
        '--compiler',
        'dart2wasm',
        'test/browser_connect_test.dart',
      ]);
    });

    test('forwards arbitrary dart test args after --', () {
      expect(parseHarnessArgs(const ['--', 'test/base_address_test.dart']), [
        'test',
        'test/base_address_test.dart',
      ]);
    });

    test('rejects unknown flags and bare --', () {
      expect(() => parseHarnessArgs(const ['--']), throwsFormatException);
      expect(
        () => parseHarnessArgs(const ['--unknown']),
        throwsFormatException,
      );
    });
  });

  test('InjectedWsHost binds distinct port-0 hosts, replies with marker, records and resets observations', () async {
    final hostA = await InjectedWsHost.start(mountPath: '/alpha-ws', tag: 0xA1);
    final hostB = await InjectedWsHost.start(mountPath: '/beta-ws', tag: 0xB2);
    try {
      expect(hostA.url.port, greaterThan(0));
      expect(hostB.url.port, greaterThan(0));
      expect(hostA.url.port, isNot(hostB.url.port));

      final session = await connectWebSocketSession(
        url: hostA.url,
        codec: SessionCodecKind.messagePack,
      );
      try {
        await session.control.write(
          FrameBytes.encode(
            SessionFrame(FrameType.message, Uint8List.fromList([1])),
          ),
        );
        final reply = await SessionFrames.read(
          session.control,
          SessionTransportKind.webSocket,
        );
        expect(reply.frame?.type, FrameType.message);
        expect(reply.frame?.payload, [0xA1]);
      } finally {
        await session.close(SessionCloseCode.done);
      }

      final observations = await _getObservations(hostA.url);
      expect(observations['paths'], ['/alpha-ws']);
      expect(observations['protocols'], [ProtocolTokens.messagePack]);
      expect(observations['origins'], [isNull]);

      // Unrelated non-upgrade path returns 404 and is not recorded as an upgrade.
      final client = HttpClient();
      try {
        final request = await client.getUrl(
          hostA.url.replace(scheme: 'http', path: '/not-found'),
        );
        final response = await request.close();
        expect(response.statusCode, HttpStatus.notFound);
        await response.drain<void>();
      } finally {
        client.close();
      }

      await _resetObservations(hostA.url);
      final afterReset = await _getObservations(hostA.url);
      expect(afterReset['paths'], isEmpty);
      expect(afterReset['protocols'], isEmpty);
      expect(afterReset['origins'], isEmpty);
    } finally {
      await Future.wait([hostA.stop(), hostB.stop()]);
    }
  });

  test('InjectedWsHost rejects duplicate single-value upgrade headers with 400 without crashing', () async {
    final host = await InjectedWsHost.start(mountPath: '/dup-ws', tag: 0xC3);
    final cases = <String, List<String>>{
      'Upgrade': ['Upgrade: websocket', 'Upgrade: h2c'],
      'Sec-WebSocket-Version': [
        'Sec-WebSocket-Version: 13',
        'Sec-WebSocket-Version: 8',
      ],
      'Sec-WebSocket-Key': [
        'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==',
        'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==',
      ],
      'Sec-WebSocket-Extensions': [
        'Sec-WebSocket-Extensions: permessage-deflate',
        'Sec-WebSocket-Extensions: x-custom',
      ],
      'Origin': ['Origin: https://a.example', 'Origin: https://b.example'],
    };
    try {
      for (final entry in cases.entries) {
        final headers = <String>[
          'Host: ${host.url.host}:${host.url.port}',
          'Connection: Upgrade',
          if (entry.key != 'Upgrade') 'Upgrade: websocket',
          if (entry.key != 'Sec-WebSocket-Key')
            'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==',
          if (entry.key != 'Sec-WebSocket-Version') 'Sec-WebSocket-Version: 13',
          ...entry.value,
        ];
        final socket = await Socket.connect(host.url.host, host.url.port);
        try {
          socket.write(
            'GET /dup-ws HTTP/1.1\r\n${headers.join('\r\n')}\r\n\r\n',
          );
          await socket.flush();
          final responseText = await utf8.decoder.bind(socket).join();
          expect(
            responseText,
            startsWith('HTTP/1.1 400'),
            reason: 'duplicate ${entry.key} header must return HTTP 400',
          );
        } finally {
          await socket.close();
        }
      }

      // The host stays healthy and does not record any malformed upgrade.
      final observations = await _getObservations(host.url);
      expect(observations['paths'], isEmpty);
      expect(observations['origins'], isEmpty);
    } finally {
      await host.stop();
    }
  });

  test('InjectedWsHost rejects malformed Sec-WebSocket-Extensions with 400 and stays healthy', () async {
    final host = await InjectedWsHost.start(mountPath: '/ext-ws', tag: 0xD4);
    try {
      final socket = await Socket.connect(host.url.host, host.url.port);
      try {
        socket.write(
          'GET /ext-ws HTTP/1.1\r\n'
          'Host: ${host.url.host}:${host.url.port}\r\n'
          'Connection: Upgrade\r\n'
          'Upgrade: websocket\r\n'
          'Sec-WebSocket-Version: 13\r\n'
          'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
          'Sec-WebSocket-Extensions: permessage-deflate; server_max_window_bits=08\r\n'
          '\r\n',
        );
        await socket.flush();
        final responseText = await utf8.decoder
            .bind(socket)
            .join()
            .timeout(const Duration(seconds: 5));
        expect(responseText, startsWith('HTTP/1.1 400'));
      } finally {
        await socket.close();
      }

      // The host stays healthy and does not record the rejected upgrade.
      final observations = await _getObservations(host.url);
      expect(observations['paths'], isEmpty);
      expect(observations['origins'], isEmpty);

      // Subsequent valid WebSocket connection still succeeds.
      final session = await connectWebSocketSession(
        url: host.url,
        codec: SessionCodecKind.messagePack,
      );
      try {
        await session.control.write(
          FrameBytes.encode(
            SessionFrame(FrameType.message, Uint8List.fromList([1])),
          ),
        );
        final reply = await SessionFrames.read(
          session.control,
          SessionTransportKind.webSocket,
        );
        expect(reply.frame?.type, FrameType.message);
        expect(reply.frame?.payload, [0xD4]);
      } finally {
        await session.close(SessionCloseCode.done);
      }
    } finally {
      await host.stop();
    }
  });
}
