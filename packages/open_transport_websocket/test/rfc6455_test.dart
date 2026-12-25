import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:open_transport_websocket/src/rfc6455.dart';
import 'package:test/test.dart';

final Uint8List _mask = Uint8List.fromList([0x11, 0x22, 0x33, 0x44]);

List<WebSocketEvent> _read(List<int> bytes, {int limit = 1024, int chunk = 0}) {
  final reader = Rfc6455Reader(limit);
  if (chunk == 0) {
    return reader.add(Uint8List.fromList(bytes));
  }
  final events = <WebSocketEvent>[];
  for (var i = 0; i < bytes.length; i += chunk) {
    final end = i + chunk > bytes.length ? bytes.length : i + chunk;
    events.addAll(reader.add(Uint8List.fromList(bytes.sublist(i, end))));
  }
  return events;
}

Uint8List _unmask(Uint8List frame, int header) {
  final mask = frame.sublist(header, header + 4);
  final payload = frame.sublist(header + 4);
  return Uint8List.fromList([
    for (var i = 0; i < payload.length; i++) payload[i] ^ mask[i & 3],
  ]);
}

void main() {
  group('OT-SES-940: ping and pong', () {
    test(
      'the empty keep-alive ping 89 00 is read as a ping with no payload',
      () {
        final events = _read([0x89, 0x00]);
        expect(events, hasLength(1));
        expect((events.single as WebSocketPing).payload, isEmpty);
      },
    );

    test('the answer to it is a masked pong with no payload', () {
      expect(Rfc6455Writer.pong(Uint8List(0), _mask), [0x8A, 0x80, ..._mask]);
    });

    test('a pong echoes the payload of the ping', () {
      final pong = Rfc6455Writer.pong(Uint8List.fromList([1, 2, 3]), _mask);
      expect(pong.sublist(0, 2), [0x8A, 0x83]);
      expect(_unmask(pong, 2), [1, 2, 3]);
    });

    test('a pong is read', () {
      expect(_read([0x8A, 0x00]).single, isA<WebSocketPong>());
    });
  });

  group('binary messages', () {
    test('a message arrives whole whatever the chunking', () {
      final payload = List<int>.generate(300, (i) => i & 0xFF);
      final frame = [0x82, 126, 0x01, 0x2C, ...payload];
      for (final chunk in [0, 1, 7, 299]) {
        final events = _read(frame, chunk: chunk);
        expect(
          (events.single as WebSocketBinary).bytes,
          payload,
          reason: '$chunk',
        );
      }
    });

    test(
      'a fragmented message is joined, with a ping between its fragments',
      () {
        final events = _read([0x02, 0x01, 0xAA, 0x89, 0x00, 0x80, 0x01, 0xBB]);
        expect(events, hasLength(2));
        expect(events[0], isA<WebSocketPing>());
        expect((events[1] as WebSocketBinary).bytes, [0xAA, 0xBB]);
      },
    );

    test('hasIncompleteMessage tracks partial headers and fragmented messages without counting control frames', () {
      final reader = Rfc6455Reader(1024);
      expect(reader.hasIncompleteMessage, isFalse);
      // Partial ping header alone is not an incomplete data message.
      expect(reader.add(Uint8List.fromList([0x89])), isEmpty);
      expect(reader.hasIncompleteMessage, isFalse);
      expect(
        reader.add(Uint8List.fromList([0x00])).single,
        isA<WebSocketPing>(),
      );
      expect(reader.hasIncompleteMessage, isFalse);
      // First byte of a fragmented binary frame starts an incomplete message.
      expect(reader.add(Uint8List.fromList([0x02])), isEmpty);
      expect(reader.hasIncompleteMessage, isTrue);
      // Completing the FIN=0 fragment keeps hasIncompleteMessage true.
      expect(reader.add(Uint8List.fromList([0x01, 0xAA])), isEmpty);
      expect(reader.hasIncompleteMessage, isTrue);
      // Interleaved ping (even split across chunks) keeps hasIncompleteMessage true.
      expect(reader.add(Uint8List.fromList([0x89])), isEmpty);
      expect(reader.hasIncompleteMessage, isTrue);
      expect(
        reader.add(Uint8List.fromList([0x00])).single,
        isA<WebSocketPing>(),
      );
      expect(reader.hasIncompleteMessage, isTrue);
      // Non-final continuation keeps hasIncompleteMessage true.
      expect(reader.add(Uint8List.fromList([0x00, 0x01, 0xBB])), isEmpty);
      expect(reader.hasIncompleteMessage, isTrue);
      // Final continuation completes the message and clears hasIncompleteMessage.
      final completed = reader.add(Uint8List.fromList([0x80, 0x01, 0xCC]));
      expect((completed.single as WebSocketBinary).bytes, [0xAA, 0xBB, 0xCC]);
      expect(reader.hasIncompleteMessage, isFalse);
      // A malformed frame stops the reader and clears hasIncompleteMessage.
      expect(reader.add(Uint8List.fromList([0x02, 0x01, 0xAA])), isEmpty);
      expect(reader.hasIncompleteMessage, isTrue);
      expect(
        reader.add(Uint8List.fromList([0x02, 0x00])).single,
        isA<WebSocketMalformed>(),
      );
      expect(reader.hasIncompleteMessage, isFalse);
    });

    test('a 64-bit length is read', () {
      final payload = List<int>.filled(0x10000, 7);
      final frame = [0x82, 127, 0, 0, 0, 0, 0, 1, 0, 0, ...payload];
      expect(
        (_read(frame, limit: 0x20000).single as WebSocketBinary).bytes.length,
        0x10000,
      );
    });

    test('a message above the limit is too large, before its bytes arrive', () {
      expect(_read([0x82, 126, 0x04, 0x01]).single, isA<WebSocketTooLarge>());
      expect(
        _read([
          0x02,
          0x7D,
          ...List<int>.filled(125, 0),
          0x80,
          0x7D,
        ], limit: 200).last,
        isA<WebSocketTooLarge>(),
      );
    });

    test('the writer masks a binary message with the given key', () {
      final payload = Uint8List.fromList(List<int>.generate(200, (i) => i));
      final frame = Rfc6455Writer.binary(payload, _mask);
      expect(frame.sublist(0, 4), [0x82, 0x80 | 126, 0x00, 200]);
      expect(frame.sublist(4, 8), _mask);
      expect(_unmask(frame, 4), payload);
    });
  });

  group('text is reported, never read as a session message (OT-SES-900)', () {
    test('a text message', () {
      expect(_read([0x81, 0x02, 0x68, 0x69]).single, isA<WebSocketText>());
    });
  });

  group('close', () {
    test('a close frame with no payload has no status code', () {
      final closed = _read([0x88, 0x00]).single as WebSocketClosed;
      expect(closed.code, isNull);
      expect(closed.reason, isEmpty);
    });

    test('a close frame with a code and a reason', () {
      final reason = utf8.encode('protocol-violation');
      final closed =
          _read([0x88, 2 + reason.length, 0x0F, 0xA1, ...reason]).single
              as WebSocketClosed;
      expect(closed.code, 4001);
      expect(closed.reason, 'protocol-violation');
    });

    test(
      'the writer sends a close frame with no status as 88 80 and a mask',
      () {
        expect(Rfc6455Writer.close(null, '', _mask), [0x88, 0x80, ..._mask]);
      },
    );

    test('the writer sends a session close as its code and its name', () {
      final frame = Rfc6455Writer.close(4003, 'unauthenticated', _mask);
      final payload = _unmask(frame, 2);
      expect(payload.sublist(0, 2), [0x0F, 0xA3]);
      expect(utf8.decode(payload.sublist(2)), 'unauthenticated');
    });

    test('nothing is read after a close frame', () {
      final reader = Rfc6455Reader(1024);
      expect(
        reader.add(Uint8List.fromList([0x88, 0x00, 0x82, 0x00])),
        hasLength(1),
      );
      expect(reader.stopped, isTrue);
      expect(reader.add(Uint8List.fromList([0x82, 0x00])), isEmpty);
    });
  });

  group('RFC 6455 faults of a server frame are malformed', () {
    final cases = <String, List<int>>{
      'a masked server frame': [0x82, 0x81, 1, 2, 3, 4, 5],
      'an RSV bit': [0xC2, 0x00],
      'an unknown opcode': [0x83, 0x00],
      'a control frame that is not final': [0x09, 0x00],
      'a control frame above 125 bytes': [0x89, 126, 0x00, 0x7E],
      'a continuation with no message': [0x80, 0x00],
      'a new message inside a message': [0x02, 0x00, 0x82, 0x00],
      'a 16-bit length below 126': [0x82, 126, 0x00, 0x7D],
      'a 64-bit length below 65536': [0x82, 127, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF],
      'a 64-bit length with the top bit set': [
        0x82,
        127,
        0x80,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
      ],
      'a close payload of one byte': [0x88, 0x01, 0x03],
      'a close reason that is not UTF-8': [0x88, 0x03, 0x03, 0xE8, 0xFF],
    };
    for (final entry in cases.entries) {
      test(entry.key, () {
        expect(
          _read(entry.value, limit: 1 << 20).last,
          isA<WebSocketMalformed>(),
        );
      });
    }
  });
}
