import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:open_transport_websocket/src/upgrade.dart';
import 'package:test/test.dart';

const _key = 'dGhlIHNhbXBsZSBub25jZQ==';

List<String>? Function(String) _headers(Map<String, List<String>> values) =>
    (name) => values[name];

final Map<String, List<String>> _good = {
  'upgrade': ['websocket'],
  'connection': ['Upgrade'],
  'sec-websocket-accept': ['s3pPLMBiTxaQ9kYGzzhZRbK+xOo='],
  'sec-websocket-protocol': ['opentransport.1.msgpack'],
};

void main() {
  group('OT-SES-005: an answer that is not 101 is refused with its status', () {
    for (final refusal in WebSocketRefusal.values) {
      test('${refusal.status} is ${refusal.name}', () {
        expect(
          () => WebSocketUpgrade.judge(
            status: refusal.status,
            header: _headers(const {}),
            key: _key,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', refusal.status)
                .having((e) => e.refusal, 'refusal', refusal),
          ),
        );
      });
    }

    for (final status in [200, 301, 401, 500]) {
      test('$status is refused and names no refusal of OT-SES-005', () {
        expect(
          () => WebSocketUpgrade.judge(
            status: status,
            header: _headers(_good),
            key: _key,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', status)
                .having((e) => e.refusal, 'refusal', isNull),
          ),
        );
      });
    }
  });

  group('RFC 6455 section 4.1: a 101 is checked', () {
    test('the accept of the RFC sample key', () {
      expect(WebSocketUpgrade.acceptFor(_key), 's3pPLMBiTxaQ9kYGzzhZRbK+xOo=');
    });

    test('a good answer gives the protocol it names', () {
      expect(
        WebSocketUpgrade.judge(status: 101, header: _headers(_good), key: _key),
        'opentransport.1.msgpack',
      );
    });

    test('Connection may list other tokens; case does not matter', () {
      final answer = {
        ..._good,
        'upgrade': ['WebSocket'],
        'connection': ['keep-alive, UPGRADE'],
      };
      expect(
        WebSocketUpgrade.judge(
          status: 101,
          header: _headers(answer),
          key: _key,
        ),
        'opentransport.1.msgpack',
      );
    });

    test(
      'no protocol, or more than one, gives null for the OT-SES-010 check',
      () {
        expect(
          WebSocketUpgrade.judge(
            status: 101,
            header: _headers({..._good}..remove('sec-websocket-protocol')),
            key: _key,
          ),
          isNull,
        );
        expect(
          WebSocketUpgrade.judge(
            status: 101,
            header: _headers({
              ..._good,
              'sec-websocket-protocol': [
                'opentransport.1.msgpack, opentransport.1.json',
              ],
            }),
            key: _key,
          ),
          isNull,
        );
      },
    );

    final broken = <String, Map<String, List<String>>>{
      'no Upgrade': {..._good}..remove('upgrade'),
      'Upgrade that is not websocket': {
        ..._good,
        'upgrade': ['h2c'],
      },
      'no Connection: upgrade': {
        ..._good,
        'connection': ['keep-alive'],
      },
      'a wrong accept': {
        ..._good,
        'sec-websocket-accept': ['AAAAAAAAAAAAAAAAAAAAAAAAAAA='],
      },
      'no accept': {..._good}..remove('sec-websocket-accept'),
      'an extension the client did not offer': {
        ..._good,
        'sec-websocket-extensions': ['permessage-deflate'],
      },
    };
    for (final entry in broken.entries) {
      test('${entry.key} is refused', () {
        expect(
          () => WebSocketUpgrade.judge(
            status: 101,
            header: _headers(entry.value),
            key: _key,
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
    }
  });

  group('RFC 8441 Extended CONNECT over HTTP/2: a 200 is checked', () {
    test('a good 200 answer gives the protocol it names', () {
      expect(
        WebSocketUpgrade.judgeHttp2(
          status: 200,
          header: _headers({
            'sec-websocket-protocol': ['opentransport.1.msgpack'],
          }),
        ),
        'opentransport.1.msgpack',
      );
    });

    test('a non-200 answer is refused with its status and refusal', () {
      expect(
        () => WebSocketUpgrade.judgeHttp2(
          status: 404,
          header: _headers(const {}),
        ),
        throwsA(
          isA<WebSocketConnectException>()
              .having((e) => e.status, 'status', 404)
              .having((e) => e.refusal, 'refusal', WebSocketRefusal.path),
        ),
      );
    });

    test('a 200 with sec-websocket-extensions is refused', () {
      expect(
        () => WebSocketUpgrade.judgeHttp2(
          status: 200,
          header: _headers({
            'sec-websocket-protocol': ['opentransport.1.msgpack'],
            'sec-websocket-extensions': ['permessage-deflate'],
          }),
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
  });

  group('the session URL is injected and judged before anything is opened', () {
    for (final url in [
      'https://example.test/desk-ws',
      'http://example.test/desk-ws',
      'ws://example.test/desk-ws',
      'wss://example.test/desk-ws?token=x',
      'wss://example.test/desk-ws#fragment',
      'wss://user@example.test/desk-ws',
    ]) {
      test('$url is refused', () {
        expect(
          connectWebSocketSession(
            url: Uri.parse(url),
            codec: SessionCodecKind.messagePack,
          ),
          throwsA(anyOf(isA<BaseAddressException>(), isA<ArgumentError>())),
        );
      });
    }
  });
}
