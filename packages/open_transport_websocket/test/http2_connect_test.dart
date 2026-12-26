@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:open_transport_websocket/src/hpack.dart';
import 'package:open_transport_websocket/src/http2.dart';
import 'package:open_transport_websocket/src/io_port.dart';
import 'package:test/test.dart';

const List<int> _clientPreface = [
  0x50,
  0x52,
  0x49,
  0x20,
  0x2a,
  0x20,
  0x48,
  0x54,
  0x54,
  0x50,
  0x2f,
  0x32,
  0x2e,
  0x30,
  0x0d,
  0x0a,
  0x0d,
  0x0a,
  0x53,
  0x4d,
  0x0d,
  0x0a,
  0x0d,
  0x0a,
];

final Uri _testUri = Uri.parse('wss://example.test/desk-ws');

Uint8List _h2Frame(int type, int flags, int streamId, List<int> payload) {
  final len = payload.length;
  return Uint8List(9 + len)
    ..[0] = (len >> 16) & 0xFF
    ..[1] = (len >> 8) & 0xFF
    ..[2] = len & 0xFF
    ..[3] = type
    ..[4] = flags
    ..[5] = (streamId >> 24) & 0x7F
    ..[6] = (streamId >> 16) & 0xFF
    ..[7] = (streamId >> 8) & 0xFF
    ..[8] = streamId & 0xFF
    ..setRange(9, 9 + len, payload);
}

Uint8List _settingsFrame(
  List<(int, int)> settings, {
  bool ack = false,
  int streamId = 0,
}) {
  final payload = BytesBuilder();
  for (final (id, value) in settings) {
    payload.add([
      (id >> 8) & 0xFF,
      id & 0xFF,
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ]);
  }
  return _h2Frame(0x4, ack ? 0x1 : 0x0, streamId, payload.takeBytes());
}

Uint8List _windowUpdate(int streamId, int increment) =>
    _h2Frame(0x8, 0, streamId, [
      (increment >> 24) & 0x7F,
      (increment >> 16) & 0xFF,
      (increment >> 8) & 0xFF,
      increment & 0xFF,
    ]);

Uint8List _goAway(int lastStreamId, int errorCode) => _h2Frame(0x7, 0, 0, [
  (lastStreamId >> 24) & 0x7F,
  (lastStreamId >> 16) & 0xFF,
  (lastStreamId >> 8) & 0xFF,
  lastStreamId & 0xFF,
  (errorCode >> 24) & 0xFF,
  (errorCode >> 16) & 0xFF,
  (errorCode >> 8) & 0xFF,
  errorCode & 0xFF,
]);

List<int> _hpackLiteral(String name, String value) {
  final n = latin1.encode(name);
  final v = latin1.encode(value);
  return [0x00, n.length, ...n, v.length, ...v];
}

List<int> _serverWsFrame(int opcode, List<int> payload) => [
  0x80 | opcode,
  payload.length,
  ...payload,
];

/// In-memory [Http2Transport] double with deterministic flush control, concurrent-flush detection,
/// and `done` error injection.
final class MemoryHttp2Transport implements Http2Transport {
  final StreamController<Uint8List> _in = StreamController<Uint8List>();
  final Completer<void> _done = Completer<void>();
  final BytesBuilder _sent = BytesBuilder(copy: false);
  final List<Uint8List> sentChunks = [];

  Completer<void>? blockNextFlush;
  bool _flushing = false;
  bool concurrentFlushDetected = false;
  bool destroyed = false;

  @override
  Stream<Uint8List> get input => _in.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void add(Uint8List bytes) {
    if (destroyed) {
      throw StateError('transport closed');
    }
    final copy = Uint8List.fromList(bytes);
    sentChunks.add(copy);
    _sent.add(copy);
  }

  @override
  Future<void> flush() async {
    if (_flushing) {
      concurrentFlushDetected = true;
      throw StateError('StreamSink is bound to a stream');
    }
    _flushing = true;
    try {
      final blocker = blockNextFlush;
      if (blocker != null) {
        blockNextFlush = null;
        await blocker.future;
      }
    } finally {
      _flushing = false;
    }
  }

  @override
  void destroy() {
    if (destroyed) {
      return;
    }
    destroyed = true;
    if (!_in.isClosed) {
      unawaited(_in.close());
    }
    if (!_done.isCompleted) {
      _done.complete();
    }
  }

  void receive(List<int> bytes) {
    if (!_in.isClosed) {
      _in.add(Uint8List.fromList(bytes));
    }
  }

  void failDone(Object error) {
    if (!_done.isCompleted) {
      _done.completeError(error);
    }
    if (!_in.isClosed) {
      unawaited(_in.close());
    }
  }

  /// Parses every HTTP/2 frame sent by the client after the 24-byte preface.
  List<(int type, int flags, int streamId, Uint8List payload)> sentFrames() {
    final raw = _sent.toBytes();
    if (raw.length < 24) {
      return const [];
    }
    final out = <(int, int, int, Uint8List)>[];
    var i = 24;
    while (i + 9 <= raw.length) {
      final len = (raw[i] << 16) | (raw[i + 1] << 8) | raw[i + 2];
      final type = raw[i + 3];
      final flags = raw[i + 4];
      final streamId =
          ((raw[i + 5] & 0x7F) << 24) |
          (raw[i + 6] << 16) |
          (raw[i + 7] << 8) |
          raw[i + 8];
      if (i + 9 + len > raw.length) {
        break;
      }
      out.add((
        type,
        flags,
        streamId,
        Uint8List.sublistView(raw, i + 9, i + 9 + len),
      ));
      i += 9 + len;
    }
    return out;
  }

  Uint8List sentRaw() => _sent.toBytes();
}

Future<void> _pump([int ticks = 8]) async {
  for (var i = 0; i < ticks; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Runs [body] inside a guarded zone and returns any uncaught async errors.
Future<List<Object>> _uncaught(Future<void> Function() body) async {
  final errors = <Object>[];
  final done = Completer<void>();
  runZonedGuarded(() async {
    try {
      await body();
      done.complete();
    } on Object catch (e, st) {
      done.completeError(e, st);
    }
  }, (e, _) => errors.add(e));
  await done.future;
  return errors;
}

/// Performs a valid RFC 8441 handshake on [transport] and returns the active [ByteChannel].
Future<(ByteChannel, String?)> _connectOk(
  MemoryHttp2Transport transport, {
  List<int>? extraResponseHeaders,
  bool endStreamOn200 = false,
}) async {
  transport
    ..receive(_settingsFrame([(0x08, 1)]))
    ..receive(
      _h2Frame(0x1, endStreamOn200 ? 0x5 : 0x4, 1, [
        0x88,
        ..._hpackLiteral('sec-websocket-protocol', 'opentransport.1.msgpack'),
        ...?extraResponseHeaders,
      ]),
    );
  final result = await Http2WebSocket.connectTransport(
    transport: transport,
    url: _testUri,
    protocols: const ['opentransport.1.msgpack'],
  );
  expect(result, isNotNull);
  return result!;
}

void main() {
  group('HPACK (RFC 7541)', () {
    test('decodes static indexed, literal, incremental indexing, dynamic lookup, and eviction', () {
      final decoder = HpackDecoder(maxTableSize: 64);
      // 1. Insert ("x-a", "12345") => size 3 + 5 + 32 = 40 (fits in 64).
      final block1 = Uint8List.fromList([
        0x88, // :status: 200
        0x40, 3, ...latin1.encode('x-a'), 5, ...latin1.encode('12345'),
      ]);
      expect(decoder.decode(block1), [(':status', '200'), ('x-a', '12345')]);

      // 2. Reference dynamic entry 62, then insert ("x-b", "67890") => size 40 (evicts x-a).
      final block2 = Uint8List.fromList([
        0xBE, // index 62 -> ('x-a', '12345')
        0x40, 3, ...latin1.encode('x-b'), 5, ...latin1.encode('67890'),
        0xBE, // index 62 is now ('x-b', '67890')
      ]);
      expect(decoder.decode(block2), [
        ('x-a', '12345'),
        ('x-b', '67890'),
        ('x-b', '67890'),
      ]);
      // Entry 63 was evicted -> throws HpackException.
      expect(
        () => decoder.decode(Uint8List.fromList([0xBF])),
        throwsA(isA<HpackException>()),
      );
    });

    test('decodes Huffman strings and rejects invalid padding and EOS', () {
      final decoder = HpackDecoder();
      // RFC 7541 C.4.1: "www.example.com" Huffman-encoded = f1 e3 c2 e5 f2 3a 6b a0 ab 90 f4 ff
      final huffHost = [
        0xf1,
        0xe3,
        0xc2,
        0xe5,
        0xf2,
        0x3a,
        0x6b,
        0xa0,
        0xab,
        0x90,
        0xf4,
        0xff,
      ];
      final block = Uint8List.fromList([
        0x01, // literal without indexing, name index 1 (:authority)
        0x80 | huffHost.length,
        ...huffHost,
      ]);
      expect(decoder.decode(block), [(':authority', 'www.example.com')]);

      // Invalid padding (0-bit in padding): 0x80 | 1, 0x00 (bits 00000 000 -> '0' then 3 zero bits)
      expect(
        () => decoder.decode(Uint8List.fromList([0x01, 0x81, 0x00])),
        throwsA(isA<HpackException>()),
      );

      // EOS symbol (30 ones: 0xFF 0xFF 0xFF 0xFC)
      expect(
        () => decoder.decode(
          Uint8List.fromList([0x01, 0x84, 0xFF, 0xFF, 0xFF, 0xFC]),
        ),
        throwsA(isA<HpackException>()),
      );
    });

    test('preserves raw Latin-1 wire byte lengths without UTF-8 drift or BOM stripping, including high-byte eviction', () {
      final decoder = HpackDecoder(maxTableSize: 64);
      // 3-byte UTF-8 BOM sequence 0xEF 0xBB 0xBF must be preserved as 3 Latin-1 code units (not stripped).
      final block = Uint8List.fromList([0x40, 1, 0x61, 3, 0xEF, 0xBB, 0xBF]);
      final decoded = decoder.decode(block);
      expect(decoded.single.$2.codeUnits, [0xEF, 0xBB, 0xBF]);

      // High-byte Latin-1 eviction: 1-byte name ('h') + 31 high-byte chars (0xC0..0xDE) + 32 = 64 B.
      // Under UTF-8 this would be 1 + 62 + 32 = 95 B (> 64) and would have evicted immediately.
      final highBytes = List<int>.generate(31, (i) => 0xC0 + i);
      final highBlock = Uint8List.fromList([
        0x40, 1, 0x68, 31, ...highBytes,
        0xBE, // index 62 must still resolve because 1 + 31 + 32 == 64 <= maxTableSize
      ]);
      final highDecoded = decoder.decode(highBlock);
      expect(highDecoded, hasLength(2));
      expect(highDecoded[1].$1, 'h');
      expect(highDecoded[1].$2.codeUnits, highBytes);
    });

    test(
      'rejects dynamic table size update after header field or exceeding max',
      () {
        final decoder = HpackDecoder(maxTableSize: 128);
        // Size update at start (<= 128) is valid.
        expect(decoder.decode(Uint8List.fromList([0x3F, 0x01, 0x88])), [
          (':status', '200'),
        ]);
        // Size update after a header field is forbidden.
        expect(
          () => decoder.decode(Uint8List.fromList([0x88, 0x20])),
          throwsA(isA<HpackException>()),
        );
        // Size update exceeding SETTINGS_HEADER_TABLE_SIZE (128) is forbidden.
        expect(
          () => decoder.decode(Uint8List.fromList([0x3F, 0x81, 0x01])),
          throwsA(isA<HpackException>()),
        );
      },
    );

    test(
      'decodes multi-byte prefix integers and rejects overflow or index 0',
      () {
        final decoder = HpackDecoder();
        expect(
          () => decoder.decode(Uint8List.fromList([0x80])),
          throwsA(isA<HpackException>()),
        );
        // Multi-byte string length (>= 127 bytes).
        final longVal = List<int>.filled(130, 0x61);
        final block = Uint8List.fromList([0x00, 1, 0x78, 0x7F, 3, ...longVal]);
        expect(decoder.decode(block).single.$2.length, 130);
      },
    );
  });

  group('HTTP/2 RFC 8441 handshake & framing', () {
    test('sends exact RFC 8441 Extended CONNECT headers, handles CONTINUATION and padded HEADERS', () async {
      final transport = MemoryHttp2Transport();
      // Split response across padded HEADERS (without END_HEADERS) + CONTINUATION (with END_HEADERS).
      final fullBlock = Uint8List.fromList([
        0x88,
        ..._hpackLiteral('sec-websocket-protocol', 'opentransport.1.msgpack'),
      ]);
      final part1 = fullBlock.sublist(0, 6);
      final part2 = fullBlock.sublist(6);
      transport
        ..receive(_settingsFrame([(0x08, 1)]))
        ..receive(
          _h2Frame(0x1, 0x08, 1, [2, ...part1, 0, 0]),
        ) // PADDED, no END_HEADERS
        ..receive(_h2Frame(0x9, 0x04, 1, part2)); // CONTINUATION + END_HEADERS

      final result = await Http2WebSocket.connectTransport(
        transport: transport,
        url: _testUri,
        protocols: const ['opentransport.1.msgpack'],
      );
      expect(result, isNotNull);
      expect(result!.$2, 'opentransport.1.msgpack');

      expect(transport.sentRaw().sublist(0, 24), _clientPreface);
      final frames = transport.sentFrames();
      final headersFrame = frames.firstWhere((f) => f.$1 == 0x1 && f.$3 == 1);
      final decoded = HpackDecoder().decode(headersFrame.$4);
      expect(decoded, [
        (':method', 'CONNECT'),
        (':protocol', 'websocket'),
        (':scheme', 'https'),
        (':authority', 'example.test'),
        (':path', '/desk-ws'),
        ('sec-websocket-version', '13'),
        ('sec-websocket-protocol', 'opentransport.1.msgpack'),
      ]);
      result.$1.destroy();
    });

    test('returns null cleanly when peer omits SETTINGS_ENABLE_CONNECT_PROTOCOL (fallback signal)', () async {
      final transport = MemoryHttp2Transport()
        ..receive(_settingsFrame(const []));
      final result = await Http2WebSocket.connectTransport(
        transport: transport,
        url: _testUri,
        protocols: const ['opentransport.1.msgpack'],
      );
      expect(result, isNull);
      final goaway = transport.sentFrames().where((f) => f.$1 == 0x7).toList();
      expect(goaway, hasLength(1));
      expect(goaway.single.$4.sublist(4, 8), [0, 0, 0, 0]); // NO_ERROR
    });

    test('refuses non-200 status with exact WebSocketConnectException.status and refusal', () async {
      final transport = MemoryHttp2Transport()
        ..receive(_settingsFrame([(0x08, 1)]))
        ..receive(_h2Frame(0x1, 0x5, 1, [0x8D])); // :status 404
      await expectLater(
        Http2WebSocket.connectTransport(
          transport: transport,
          url: _testUri,
          protocols: const ['opentransport.1.msgpack'],
        ),
        throwsA(
          isA<WebSocketConnectException>()
              .having((e) => e.status, 'status', 404)
              .having((e) => e.refusal, 'refusal', WebSocketRefusal.path),
        ),
      );
    });

    test('refuses invalid SETTINGS_ENABLE_CONNECT_PROTOCOL value (2) and ENABLE_PUSH = 1', () async {
      for (final setting in [(0x08, 2), (0x02, 1)]) {
        final transport = MemoryHttp2Transport()
          ..receive(_settingsFrame([setting]));
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: transport,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        );
      }
    });

    test('refuses oversized frames (> 16,384 B) including DATA with FRAME_SIZE_ERROR', () async {
      final transport = MemoryHttp2Transport();
      final (channel, _) = await _connectOk(transport);
      final ended = Completer<void>();
      channel.input.listen((_) {}, onDone: ended.complete);

      // Send a 16,385-byte DATA frame on stream 1 (violates local SETTINGS_MAX_FRAME_SIZE).
      transport.receive(_h2Frame(0x0, 0x0, 1, Uint8List(16385)));
      await ended.future;
      final goaways = transport.sentFrames().where((f) => f.$1 == 0x7).toList();
      expect(goaways, isNotEmpty);
      expect(goaways.last.$4[7], 0x6, reason: 'FRAME_SIZE_ERROR');
    });

    test('serializes PING ACK and WINDOW_UPDATE during a blocked DATA flush without collision', () async {
      final errors = await _uncaught(() async {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        channel.input.listen((_) {});

        // Block the DATA flush, then receive a PING while flush is in flight.
        final unblock = Completer<void>();
        transport.blockNextFlush = unblock;
        channel.add(Uint8List.fromList([1, 2, 3, 4]));
        final flushFuture = channel.flush();
        await _pump();

        transport.receive(_h2Frame(0x6, 0x0, 0, [1, 2, 3, 4, 5, 6, 7, 8]));
        await _pump();
        expect(transport.concurrentFlushDetected, isFalse);

        unblock.complete();
        await flushFuture;
        await _pump();

        expect(transport.concurrentFlushDetected, isFalse);
        final pingAcks = transport
            .sentFrames()
            .where((f) => f.$1 == 0x6 && (f.$2 & 0x1) != 0)
            .toList();
        expect(pingAcks, hasLength(1));
        expect(pingAcks.single.$4, [1, 2, 3, 4, 5, 6, 7, 8]);
        channel.destroy();
      });
      expect(errors, isEmpty);
    });

    test('observes transport.done error after PING without leaking an unhandled async error', () async {
      final errors = await _uncaught(() async {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        final ended = Completer<void>();
        channel.input.listen((_) {}, onDone: ended.complete);

        transport
          ..receive(_h2Frame(0x6, 0x0, 0, [9, 9, 9, 9, 9, 9, 9, 9]))
          ..failDone(const SocketException('connection reset by peer'));
        await ended.future;
        await _pump();
      });
      expect(errors, isEmpty);
    });

    test('preserves close echo when Close + END_STREAM arrive together through IoWebSocketPort', () async {
      final transport = MemoryHttp2Transport();
      final (channel, _) = await _connectOk(transport);
      final port = IoWebSocketPort(channel, Random(1));
      final closed = Completer<WebSocketClosed>();
      final sub = port.events.listen((e) {
        if (e is WebSocketClosed && !closed.isCompleted) {
          closed.complete(e);
        }
      });

      // Server sends RFC 6455 close 1000 "done" with HTTP/2 END_STREAM = 1 in one DATA frame.
      final closePayload = [0x03, 0xE8, ...utf8.encode('done')];
      transport.receive(
        _h2Frame(0x0, 0x1, 1, _serverWsFrame(0x8, closePayload)),
      );
      final event = await closed.future;
      expect(event.code, 1000);
      expect(event.reason, 'done');
      await _pump();

      // IoWebSocketPort waited for _answerClose before _onDone destroyed the channel.
      final clientDataFrames = transport
          .sentFrames()
          .where((f) => f.$1 == 0x0 && f.$3 == 1 && f.$4.isNotEmpty)
          .toList();
      expect(clientDataFrames, hasLength(1));
      expect(clientDataFrames.single.$4[0], 0x88);
      await sub.cancel();
    });

    test('keeps stream 1 alive on GOAWAY(NO_ERROR, last_stream_id >= 1) and closes on error GOAWAY', () async {
      final transport = MemoryHttp2Transport();
      final (channel, _) = await _connectOk(transport);
      final received = <Uint8List>[];
      final ended = Completer<void>();
      channel.input.listen(received.add, onDone: ended.complete);

      // Graceful GOAWAY with last_stream_id = 1, NO_ERROR -> stream 1 stays open.
      transport
        ..receive(_goAway(1, 0))
        ..receive(_h2Frame(0x0, 0x0, 1, [0xAA, 0xBB]));
      await _pump();
      expect(ended.isCompleted, isFalse);
      expect(received, [
        Uint8List.fromList([0xAA, 0xBB]),
      ]);

      // Error GOAWAY (INTERNAL_ERROR = 2) -> stream 1 closes.
      transport.receive(_goAway(1, 2));
      await ended.future;
    });

    test('enforces RFC 9113 / RFC 8441 frame validation rules uniformly in active phase', () async {
      final violations = <String, Uint8List>{
        'DATA on stream 0': _h2Frame(0x0, 0x0, 0, [1]),
        'HEADERS on stream 0': _h2Frame(0x1, 0x4, 0, [0x88]),
        'RST_STREAM on stream 0': _h2Frame(0x3, 0x0, 0, [0, 0, 0, 0]),
        'RST_STREAM bad len': _h2Frame(0x3, 0x0, 1, [0, 0]),
        'PUSH_PROMISE after handshake': _h2Frame(0x5, 0x4, 1, [
          0,
          0,
          0,
          2,
          0x88,
        ]),
        'orphaned CONTINUATION after handshake': _h2Frame(0x9, 0x4, 1, [0x88]),
        'SETTINGS on stream 1': _settingsFrame(const [], streamId: 1),
        'SETTINGS ACK with payload': _h2Frame(0x4, 0x1, 0, [0]),
        'PING on stream 1': _h2Frame(0x6, 0x0, 1, List.filled(8, 0)),
        'GOAWAY on stream 1': _h2Frame(0x7, 0x0, 1, List.filled(8, 0)),
        'ENABLE_CONNECT_PROTOCOL 1 -> 0': _settingsFrame([(0x08, 0)]),
      };
      for (final entry in violations.entries) {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        final ended = Completer<void>();
        channel.input.listen((_) {}, onDone: ended.complete);

        transport.receive(entry.value);
        await ended.future;
        expect(
          transport.sentFrames().any((f) => f.$1 == 0x7),
          isTrue,
          reason: 'expected GOAWAY for ${entry.key}',
        );
      }
    });

    test('refuses invalid response header values (CR/LF/NUL/surrounding whitespace)', () async {
      for (final badValue in [
        'opentransport.1.msgpack ',
        ' opentransport.1.msgpack',
        'opentransport.1.msgpack\r\nX-Injected: 1',
        'opentransport.1.msgpack\x00',
      ]) {
        final transport = MemoryHttp2Transport()
          ..receive(_settingsFrame([(0x08, 1)]))
          ..receive(
            _h2Frame(0x1, 0x4, 1, [
              0x88,
              ..._hpackLiteral('sec-websocket-protocol', badValue),
            ]),
          );
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: transport,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        );
      }
    });

    test(
      'flow control blocks DATA flush at 0 window and resumes on WINDOW_UPDATE',
      () async {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        channel.input.listen((_) {});

        // Shrink peer stream send window to 4 bytes via SETTINGS_INITIAL_WINDOW_SIZE = 4.
        transport.receive(_settingsFrame([(0x04, 4)]));
        await _pump();

        var flushed = false;
        channel.add(Uint8List.fromList([1, 2, 3, 4, 5, 6]));
        final flushFuture = channel.flush().then((_) => flushed = true);
        await _pump();
        expect(
          flushed,
          isFalse,
          reason: 'only 4 of 6 bytes fit in send window',
        );

        transport.receive(_windowUpdate(1, 4));
        await flushFuture;
        expect(flushed, isTrue);
        channel.destroy();
      },
    );

    test('refuses oversized frame (> 16,384 B) before CONNECT response with FRAME_SIZE_ERROR', () async {
      final transport = MemoryHttp2Transport()
        ..receive(_settingsFrame([(0x08, 1)]))
        ..receive(_h2Frame(0x1, 0x4, 1, Uint8List(16385)));
      await expectLater(
        Http2WebSocket.connectTransport(
          transport: transport,
          url: _testUri,
          protocols: const ['opentransport.1.msgpack'],
        ),
        throwsA(
          isA<WebSocketConnectException>().having(
            (e) => e.status,
            'status',
            isNull,
          ),
        ),
      );
      final goaways = transport.sentFrames().where((f) => f.$1 == 0x7).toList();
      expect(goaways, hasLength(1));
      expect(goaways.single.$4[7], 0x6, reason: 'FRAME_SIZE_ERROR');
    });

    test('refuses receive-window overflow with FLOW_CONTROL_ERROR', () async {
      final transport = MemoryHttp2Transport()
        ..receive(_settingsFrame([(0x08, 1)]))
        ..receive(
          _h2Frame(0x1, 0x4, 1, [
            0x88,
            ..._hpackLiteral(
              'sec-websocket-protocol',
              'opentransport.1.msgpack',
            ),
          ]),
        );
      final result = await Http2WebSocket.connectTransport(
        transport: transport,
        url: _testUri,
        protocols: const ['opentransport.1.msgpack'],
        initialReceiveWindow: 100,
      );
      final channel = result!.$1;
      final ended = Completer<void>();
      channel.input.listen((_) {}, onDone: ended.complete);

      // Send 101 bytes of DATA exceeding the 100-byte receive window -> FLOW_CONTROL_ERROR (0x3).
      transport.receive(_h2Frame(0x0, 0x0, 1, Uint8List(101)));
      await ended.future;
      final goaways = transport.sentFrames().where((f) => f.$1 == 0x7).toList();
      expect(goaways, hasLength(1));
      expect(goaways.single.$4[7], 0x3, reason: 'FLOW_CONTROL_ERROR');
    });

    test('latches closing and sends at most one GOAWAY on PING/SETTINGS flood against blocked writer', () async {
      final errors = await _uncaught(() async {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        final ended = Completer<void>();
        channel.input.listen((_) {}, onDone: ended.complete);

        final blocker = Completer<void>();
        transport.blockNextFlush = blocker;
        channel.add(Uint8List.fromList([1, 2, 3]));
        unawaited(channel.flush().then<void>((_) {}, onError: (Object _) {}));
        await _pump();

        for (var i = 0; i < 80; i++) {
          transport.receive(
            _h2Frame(0x6, 0x0, 0, [0, 0, 0, 0, 0, 0, 0, i & 0xFF]),
          );
        }
        for (var i = 0; i < 20; i++) {
          transport.receive(_settingsFrame(const []));
        }
        await ended.future.timeout(const Duration(seconds: 2));
        expect(transport.destroyed, isTrue);
        blocker.complete();
        await _pump();
        final goaways = transport
            .sentFrames()
            .where((f) => f.$1 == 0x7)
            .toList();
        expect(goaways.length, lessThanOrEqualTo(1));
      });
      expect(errors, isEmpty);
    });

    test('handles WINDOW_UPDATE and emits replenishment WINDOW_UPDATE during a blocked DATA flush without collision', () async {
      final errors = await _uncaught(() async {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        channel.input.listen((_) {});

        final blocker = Completer<void>();
        transport.blockNextFlush = blocker;
        channel.add(Uint8List.fromList([1, 2, 3, 4]));
        final flushFuture = channel.flush();
        await _pump();

        // Receive both peer WINDOW_UPDATEs and >= 512 KiB of DATA (33 * 16,384 B = 540,672 B)
        // during the blocked flush so the client enqueues its own replenishment WINDOW_UPDATEs.
        transport
          ..receive(_windowUpdate(0, 1024))
          ..receive(_windowUpdate(1, 1024));
        final chunk = Uint8List(16384);
        for (var i = 0; i < 33; i++) {
          transport.receive(_h2Frame(0x0, 0x0, 1, chunk));
        }
        await _pump();
        expect(transport.concurrentFlushDetected, isFalse);

        blocker.complete();
        await flushFuture;
        await _pump();
        expect(transport.concurrentFlushDetected, isFalse);

        final sentUpdates = transport
            .sentFrames()
            .where((f) => f.$1 == 0x8)
            .toList();
        // Initial connection WINDOW_UPDATE + replenished connection and stream 1 WINDOW_UPDATEs.
        expect(sentUpdates.length, greaterThanOrEqualTo(3));
        expect(sentUpdates.any((f) => f.$3 == 1), isTrue);
        channel.destroy();
      });
      expect(errors, isEmpty);
    });

    test('refuses non-zero stream != 1 (except PRIORITY) in both handshake and active phases', () async {
      final badFrames = <String, Uint8List>{
        'DATA on stream 3': _h2Frame(0x0, 0x0, 3, [1]),
        'HEADERS on stream 3': _h2Frame(0x1, 0x4, 3, [0x88]),
        'RST_STREAM on stream 3': _h2Frame(0x3, 0x0, 3, [0, 0, 0, 0]),
        'WINDOW_UPDATE on stream 3': _windowUpdate(3, 16),
      };
      for (final entry in badFrames.entries) {
        final t1 = MemoryHttp2Transport()
          ..receive(_settingsFrame([(0x08, 1)]))
          ..receive(entry.value);
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: t1,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(isA<WebSocketConnectException>()),
          reason: 'handshake must refuse ${entry.key}',
        );

        final t2 = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(t2);
        final ended = Completer<void>();
        channel.input.listen((_) {}, onDone: ended.complete);
        t2.receive(entry.value);
        await ended.future;
        expect(
          t2.sentFrames().any((f) => f.$1 == 0x7 && f.$4[7] == 0x1),
          isTrue,
          reason: 'active must send PROTOCOL_ERROR for ${entry.key}',
        );
      }

      // PRIORITY on stream 3 is allowed per RFC 9113.
      final tOk = MemoryHttp2Transport()
        ..receive(_settingsFrame([(0x08, 1)]))
        ..receive(_h2Frame(0x2, 0x0, 3, [0, 0, 0, 0, 15]))
        ..receive(
          _h2Frame(0x1, 0x4, 1, [
            0x88,
            ..._hpackLiteral(
              'sec-websocket-protocol',
              'opentransport.1.msgpack',
            ),
          ]),
        );
      final ok = await Http2WebSocket.connectTransport(
        transport: tOk,
        url: _testUri,
        protocols: const ['opentransport.1.msgpack'],
      );
      expect(ok, isNotNull);
      ok!.$1.destroy();
    });

    test(
      'refuses HEADERS on established CONNECT stream 1 with PROTOCOL_ERROR',
      () async {
        final transport = MemoryHttp2Transport();
        final (channel, _) = await _connectOk(transport);
        final ended = Completer<void>();
        channel.input.listen((_) {}, onDone: ended.complete);

        transport.receive(_h2Frame(0x1, 0x5, 1, [0x88]));
        await ended.future;
        final goaways = transport
            .sentFrames()
            .where((f) => f.$1 == 0x7)
            .toList();
        expect(goaways, hasLength(1));
        expect(goaways.single.$4[7], 0x1, reason: 'PROTOCOL_ERROR');
      },
    );

    test('refuses invalid handshake-phase frames and invalid response header names', () async {
      final badHandshakeFrames = <String, Uint8List>{
        'DATA on stream 0': _h2Frame(0x0, 0x0, 0, [1]),
        'HEADERS on stream 0': _h2Frame(0x1, 0x4, 0, [0x88]),
        'RST_STREAM on stream 0': _h2Frame(0x3, 0x0, 0, [0, 0, 0, 0]),
        'PUSH_PROMISE on stream 1': _h2Frame(0x5, 0x4, 1, [0, 0, 0, 2, 0x88]),
        'SETTINGS on stream 1': _settingsFrame(const [], streamId: 1),
        'SETTINGS ACK with payload': _h2Frame(0x4, 0x1, 0, [0]),
        'PING on stream 1': _h2Frame(0x6, 0x0, 1, List.filled(8, 0)),
        'GOAWAY on stream 1': _h2Frame(0x7, 0x0, 1, List.filled(8, 0)),
        'RST_STREAM bad len': _h2Frame(0x3, 0x0, 1, [0, 0]),
      };
      for (final entry in badHandshakeFrames.entries) {
        final transport = MemoryHttp2Transport()
          ..receive(_settingsFrame([(0x08, 1)]))
          ..receive(entry.value);
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: transport,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(isA<WebSocketConnectException>()),
          reason: 'handshake must refuse ${entry.key}',
        );
      }

      for (final badName in [
        'Sec-WebSocket-Protocol',
        'bad name',
        'bad\x01name',
        'bad:name',
        '',
      ]) {
        final transport = MemoryHttp2Transport()
          ..receive(_settingsFrame([(0x08, 1)]))
          ..receive(
            _h2Frame(0x1, 0x4, 1, [0x88, ..._hpackLiteral(badName, 'value')]),
          );
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: transport,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(isA<WebSocketConnectException>()),
          reason: 'must refuse invalid header name "$badName"',
        );
      }
    });
  });

  group('port resolution and proxy selection', () {
    test('resolveWssPort maps port-less wss:// to 443 and preserves explicit non-default port', () {
      expect(resolveWssPort(Uri.parse('wss://example.test/desk-ws')), 443);
      final zeroPort = Uri(
        scheme: 'wss',
        host: 'example.test',
        port: 0,
        path: '/desk-ws',
      );
      expect(resolveWssPort(zeroPort), 443);
      const nonDefault = 8443;
      final explicitPort = Uri(
        scheme: 'wss',
        host: 'example.test',
        port: nonDefault,
        path: '/desk-ws',
      );
      expect(resolveWssPort(explicitPort), nonDefault);
    });

    test(
      'shouldUseDirectHttp2 returns true only for DIRECT proxy directive',
      () {
        expect(shouldUseDirectHttp2('DIRECT'), isTrue);
        expect(shouldUseDirectHttp2(' direct '), isTrue);
        expect(shouldUseDirectHttp2('PROXY proxy.example'), isFalse);
        expect(shouldUseDirectHttp2('SOCKS5 proxy.example'), isFalse);
      },
    );

    test('parseProxyDirectives parses DIRECT and PROXY entries (with optional credentials) and refuses unsupported or malformed entries without leaking secrets', () {
      expect(parseProxyDirectives('DIRECT'), [null]);
      const defaultHttp = 80;
      expect(parseProxyDirectives('PROXY proxy.example'), [
        (host: 'proxy.example', port: defaultHttp, credentials: null),
      ]);
      const proxyPort = 3128;
      expect(parseProxyDirectives('PROXY proxy.example:$proxyPort; DIRECT'), [
        (host: 'proxy.example', port: proxyPort, credentials: null),
        null,
      ]);
      expect(parseProxyDirectives('PROXY user:pass@proxy.example:$proxyPort'), [
        (host: 'proxy.example', port: proxyPort, credentials: 'user:pass'),
      ]);
      // Password containing `@` and `:` splits at the last `@`.
      expect(
        parseProxyDirectives('PROXY user:p@ss:word@proxy.example:$proxyPort'),
        [
          (
            host: 'proxy.example',
            port: proxyPort,
            credentials: 'user:p@ss:word',
          ),
        ],
      );
      expect(parseProxyDirectives('PROXY user:pass@[2001:db8::1]:$proxyPort'), [
        (host: '2001:db8::1', port: proxyPort, credentials: 'user:pass'),
      ]);

      const socksPort = 1080;
      const secretToken = 's3cr3tPass';
      const invalidDirectives = [
        'PROXY bad@host',
        'SOCKS5 user:$secretToken@proxy.example:$socksPort',
        'PROXY bad host',
        'PROXY user:$secretToken@proxy.example:$proxyPort\r\nX-Injected: 1',
        'PROXY user:$secretToken@proxy.example:$proxyPort\r\n',
        'PROXY user:$secretToken @proxy.example:$proxyPort',
        'PROXY @proxy.example:$proxyPort',
        'PROXY user:$secretToken@proxy.example:0',
        'PROXY user:$secretToken@proxy.example:65536',
        'PROXY user:$secretToken@proxy.example:',
      ];
      for (final directive in invalidDirectives) {
        expect(
          () => parseProxyDirectives(directive),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', isNull)
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains(secretToken)),
                )
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('bad@host')),
                )
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('proxy.example')),
                )
                .having((e) => e.message, 'message', isNot(contains('SOCKS5'))),
          ),
          reason: 'must reject directive without leaking its contents',
        );
      }
    });

    test('parseProxyConnectResponse accepts 200 and rejects non-200 or malformed responses with null status', () {
      expect(
        () => parseProxyConnectResponse(
          ascii.encode('HTTP/1.1 200 Connection Established'),
        ),
        returnsNormally,
      );
      expect(
        () => parseProxyConnectResponse(
          ascii.encode(
            'HTTP/1.0 200 Connection Established\r\nProxy-Agent: test',
          ),
        ),
        returnsNormally,
      );

      for (final (code, phrase) in [
        (403, 'Forbidden'),
        (503, 'Service Unavailable'),
      ]) {
        expect(
          () =>
              parseProxyConnectResponse(ascii.encode('HTTP/1.1 $code $phrase')),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', isNull)
                .having((e) => e.refusal, 'refusal', isNull)
                .having((e) => e.message, 'message', contains('$code')),
          ),
          reason: 'proxy $code must not forge an OT-SES-005 origin refusal',
        );
      }

      for (final malformed in [
        'GARBAGE 200 OK',
        'HTTP/1.1 20',
        'HTTP/1.1 2000 OK',
        'HTTP/1.1 abc OK',
        'HTTP/1.1 200 OK\r\nMalformedHeaderWithoutColon',
        'HTTP/1.1 200 OK\r\n:empty-name',
      ]) {
        expect(
          () => parseProxyConnectResponse(ascii.encode(malformed)),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', isNull)
                .having((e) => e.refusal, 'refusal', isNull),
          ),
          reason: 'must reject malformed CONNECT response: $malformed',
        );
      }
    });

    test('formatProxyConnectAuthority brackets IPv6 hosts and buildProxyConnectRequest attaches Proxy-Authorization only when credentials exist', () {
      expect(
        formatProxyConnectAuthority(Uri.parse('wss://example.test/desk-ws')),
        'example.test:443',
      );
      final ipv6Default = Uri.parse('wss://[2001:db8::1]/desk-ws');
      expect(formatProxyConnectAuthority(ipv6Default), '[2001:db8::1]:443');

      const explicitPort = 8443;
      final ipv6Explicit = Uri(
        scheme: 'wss',
        host: '2001:db8::1',
        port: explicitPort,
        path: '/desk-ws',
      );
      expect(
        formatProxyConnectAuthority(ipv6Explicit),
        '[2001:db8::1]:$explicitPort',
      );

      final unauth = ascii.decode(buildProxyConnectRequest(ipv6Default));
      expect(
        unauth,
        'CONNECT [2001:db8::1]:443 HTTP/1.1\r\n'
        'Host: [2001:db8::1]:443\r\n\r\n',
      );
      expect(unauth, isNot(contains('Proxy-Authorization')));

      const creds = 'user:p@ss:word';
      final expectedToken = base64.encode(utf8.encode(creds));
      final auth = ascii.decode(
        buildProxyConnectRequest(ipv6Default, credentials: creds),
      );
      expect(
        auth,
        'CONNECT [2001:db8::1]:443 HTTP/1.1\r\n'
        'Host: [2001:db8::1]:443\r\n'
        'Proxy-Authorization: Basic $expectedToken\r\n\r\n',
      );
    });
  });

  group('HTTP/1.1 fallback transport and closed-after-TLS error mapping', () {
    test('RawTransportChannel observes transport.done error before 101 without uncaught zone errors', () async {
      final errors = await _uncaught(() async {
        final transport = MemoryHttp2Transport();
        final channel = RawTransportChannel(transport);
        transport.failDone(const SocketException('connection reset by peer'));
        await _pump();
        await expectLater(
          channel.responseHead,
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.message,
              'message',
              contains('connection reset by peer'),
            ),
          ),
        );
        channel.destroy();
      });
      expect(errors, isEmpty);
    });

    test('RawTransportChannel failing responseHead before it is awaited produces zero uncaught zone errors', () async {
      final errors = await _uncaught(() async {
        final transport = MemoryHttp2Transport();
        final channel = RawTransportChannel(transport);
        // Close the transport before responseHead is ever awaited.
        transport.destroy();
        await _pump();
        await expectLater(
          channel.responseHead,
          throwsA(isA<WebSocketConnectException>()),
        );
      });
      expect(errors, isEmpty);
    });

    test('upgradeHttp1Transport maps StateError and IOException on add/flush to WebSocketConnectException', () async {
      final errors = await _uncaught(() async {
        // 1. Socket closed before add() -> StateError mapped to WebSocketConnectException.
        final closedBeforeAdd = MemoryHttp2Transport()..destroy();
        await expectLater(
          upgradeHttp1Transport(
            transport: closedBeforeAdd,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
            random: Random(1),
          ),
          throwsA(isA<WebSocketConnectException>()),
        );

        // 2. Async StateError during flush() -> mapped to WebSocketConnectException.
        final failFlushState = _FailingFlushTransport(
          StateError('the connection is closed'),
        );
        await expectLater(
          upgradeHttp1Transport(
            transport: failFlushState,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
            random: Random(1),
          ),
          throwsA(isA<WebSocketConnectException>()),
        );
        expect(failFlushState.destroyed, isTrue);

        // 3. Async IOException during flush() -> mapped to WebSocketConnectException.
        final failFlushIo = _FailingFlushTransport(
          const SocketException('broken pipe'),
        );
        await expectLater(
          upgradeHttp1Transport(
            transport: failFlushIo,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
            random: Random(1),
          ),
          throwsA(isA<WebSocketConnectException>()),
        );
        expect(failFlushIo.destroyed, isTrue);
      });
      expect(errors, isEmpty);
    });

    test('Http2WebSocket.connectTransport maps StateError and IOException during preface or HEADERS write to WebSocketConnectException with zero uncaught zone errors', () async {
      final errors = await _uncaught(() async {
        // 1. Transport closed before preface write -> StateError mapped to WebSocketConnectException.
        final closedBeforePreface = MemoryHttp2Transport()..destroy();
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: closedBeforePreface,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        );

        // 2. Transport closes right before HEADERS write (3rd write: after preface and SETTINGS ACK).
        final failBeforeHeadersState = _FailOnNthWriteTransport(
          failOnWriteNumber: 3,
          error: StateError('the connection is closed'),
        )..receive(_settingsFrame([(0x08, 1)]));
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: failBeforeHeadersState,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        );
        expect(failBeforeHeadersState.destroyed, isTrue);

        // 3. Transport throws IOException on HEADERS flush -> mapped to WebSocketConnectException.
        final failBeforeHeadersIo = _FailOnNthWriteTransport(
          failOnWriteNumber: 3,
          error: const SocketException('broken pipe'),
          failOnFlush: true,
        )..receive(_settingsFrame([(0x08, 1)]));
        await expectLater(
          Http2WebSocket.connectTransport(
            transport: failBeforeHeadersIo,
            url: _testUri,
            protocols: const ['opentransport.1.msgpack'],
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        );
        expect(failBeforeHeadersIo.destroyed, isTrue);
      });
      expect(errors, isEmpty);
    });

    test('verifyPeerCertificatePins fails closed as WebSocketConnectException on closed/failed socket', () {
      final pin = [Uint8List(32)];
      // Closed RawSecureSocket.peerCertificate throws TypeError when _secureFilter is null.
      final absent = <Object?>[null];
      expect(
        () => verifyPeerCertificatePins(
          () => absent.first as X509Certificate,
          pin,
        ),
        throwsA(isA<WebSocketConnectException>()),
      );
      expect(
        () => verifyPeerCertificatePins(() => throw StateError('closed'), pin),
        throwsA(isA<WebSocketConnectException>()),
      );
      expect(
        () => verifyPeerCertificatePins(
          () => throw const SocketException('reset'),
          pin,
        ),
        throwsA(isA<WebSocketConnectException>()),
      );
      expect(
        () => verifyPeerCertificatePins(() => null, pin),
        throwsA(isA<WebSocketConnectException>()),
      );
    });
  });

  group('serverCertificateHashes validation', () {
    test('refuses non-32-byte hash', () async {
      await expectLater(
        connectWebSocketSession(
          url: _testUri,
          codec: SessionCodecKind.messagePack,
          serverCertificateHashes: [Uint8List(16)],
        ),
        throwsArgumentError,
      );
    });
  });
}

final class _FailingFlushTransport extends MemoryHttp2Transport {
  _FailingFlushTransport(this._flushError);

  final Object _flushError;

  @override
  Future<void> flush() => Future<void>.error(_flushError);
}

final class _FailOnNthWriteTransport extends MemoryHttp2Transport {
  _FailOnNthWriteTransport({
    required this.failOnWriteNumber,
    required this.error,
    this.failOnFlush = false,
  });

  final int failOnWriteNumber;
  final Object error;
  final bool failOnFlush;
  int _writes = 0;

  @override
  void add(Uint8List bytes) {
    _writes++;
    if (!failOnFlush && _writes == failOnWriteNumber) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    super.add(bytes);
  }

  @override
  Future<void> flush() {
    if (failOnFlush && _writes == failOnWriteNumber) {
      return Future<void>.error(error);
    }
    return super.flush();
  }
}
