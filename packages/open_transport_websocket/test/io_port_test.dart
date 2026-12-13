// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:open_transport_websocket/src/io_port.dart';
import 'package:test/test.dart';

Future<void> _pump() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A [ByteChannel] in memory. While [stall] holds, no flush completes: the peer stopped reading.
final class FakeChannel implements ByteChannel {
  final StreamController<Uint8List> _input = StreamController<Uint8List>();

  /// Every write the port handed to the transport, in order.
  final List<Uint8List> added = [];

  /// Holds every flush until it completes.
  Completer<void>? stall;

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  void add(Uint8List bytes) => added.add(Uint8List.fromList(bytes));

  @override
  Future<void> flush() => stall?.future ?? Future<void>.value();

  @override
  void destroy() {
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
  }

  /// Delivers [bytes] from the server as one chunk.
  void receive(List<int> bytes) => _input.add(Uint8List.fromList(bytes));
}

/// A frame as a server writes it: final and unmasked.
List<int> _server(int opcode, List<int> payload) {
  final length = payload.length;
  return [
    0x80 | opcode,
    if (length < 126) length else ...[126, length >> 8, length & 0xFF],
    ...payload,
  ];
}

List<int> _close(int code, String reason) =>
    _server(0x8, [code >> 8, code & 0xFF, ...utf8.encode(reason)]);

/// The payload of a masked client frame whose header is two bytes.
Uint8List _unmask(Uint8List frame) => Uint8List.fromList([
  for (var i = 6; i < frame.length; i++) frame[i] ^ frame[2 + ((i - 6) & 3)],
]);

/// Runs [body] and returns every error that reached its zone uncaught.
Future<List<Object>> _uncaught(Future<void> Function() body) async {
  final errors = <Object>[];
  final done = Completer<void>();
  runZonedGuarded(() async {
    await body();
    done.complete();
  }, (error, _) => errors.add(error));
  await done.future;
  return errors;
}

void main() {
  _connectFailures();

  test('a ping flood from a peer that stops reading holds one pong, then the latest is answered', () async {
    final channel = FakeChannel();
    final port = IoWebSocketPort(channel, Random(1));
    final events = port.events.listen((_) {});
    channel.stall = Completer<void>();
    const pings = 100000;
    channel.receive([
      for (var i = 0; i < pings; i++)
        ..._server(0x9, [i >> 8 & 0xFF, i & 0xFF]),
    ]);
    await _pump();
    expect(
      channel.added,
      hasLength(1),
      reason: 'one pong is with the transport',
    );
    channel.stall!.complete();
    channel.stall = null;
    await _pump();
    expect(channel.added, hasLength(2));
    final last = channel.added.last;
    expect(last[0], 0x8A);
    expect(_unmask(last), [(pings - 1) >> 8 & 0xFF, (pings - 1) & 0xFF]);
    await port.close(null, '');
    await events.cancel();
  });

  group('the answer to a peer close echoes only a code that may be sent (RFC 6455 7.4.1)', () {
    for (final (code, echoed) in [
      (4003, 4003),
      (1000, 1000),
      (3000, 3000),
      (1005, null),
      (1006, null),
      (1015, null),
      (999, null),
      (1016, null),
      (5000, null),
    ]) {
      test('$code is answered with ${echoed ?? 'no status code'}', () async {
        final channel = FakeChannel();
        final port = IoWebSocketPort(channel, Random(1));
        final events = port.events.listen((_) {});
        channel.receive(_close(code, 'x'));
        await _pump();
        final answer = _unmask(channel.added.single);
        expect(channel.added.single[0], 0x88);
        if (echoed == null) {
          expect(answer, isEmpty);
        } else {
          expect((answer[0] << 8) | answer[1], echoed);
        }
        await events.cancel();
      });
    }
  });

  group('a write the session makes itself never fails unobserved', () {
    late FakeChannel channel;
    late DuplexSession duplex;

    Future<void> openStreamOne() async {
      channel = FakeChannel();
      duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1)),
        codec: SessionCodecKind.messagePack,
      );
      final stream = await duplex.openStream();
      await stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
    }

    test('a RESET and the close frame in one chunk', () async {
      final errors = await _uncaught(() async {
        await openStreamOne();
        channel.receive([
          ..._server(
            0x2,
            WebsocketMessage.write(
              1,
              SessionFrame.reset(StreamResetCode.cancel),
            ),
          ),
          ..._close(4003, 'unauthenticated'),
        ]);
        await _pump();
      });
      expect(errors, isEmpty);
      expect(duplex.closeCode, SessionCloseCode.unauthenticated);
    });

    test('END, a frame after it, and the close frame in one chunk', () async {
      final errors = await _uncaught(() async {
        await openStreamOne();
        channel.receive([
          ..._server(0x2, WebsocketMessage.write(1, SessionFrame.end)),
          ..._server(
            0x2,
            WebsocketMessage.write(
              1,
              SessionFrame(FrameType.message, Uint8List.fromList([0xC0])),
            ),
          ),
          ..._close(1000, 'done'),
        ]);
        await _pump();
      });
      expect(errors, isEmpty);
      expect(duplex.closeCode, SessionCloseCode.done);
    });
  });
}

void _connectFailures() {
  test('a connection that fails is WebSocketConnectException with no status, not a SocketException', () async {
    await expectLater(
      connectWebSocketSession(
        url: Uri.parse('wss://no-such-host.invalid/desk-ws'),
        codec: SessionCodecKind.messagePack,
        connectTimeout: const Duration(seconds: 10),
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
