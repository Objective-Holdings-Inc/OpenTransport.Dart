// OT-SES-923 (issue 121): the ids that wait for the answer to a RESET on the WebSocket client.
// Kept free of `dart:io` so the same suite runs on both the Dart VM and `dart2wasm`.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'support/memory_port.dart';

const _codec = SessionCodecKind.messagePack;
final _itemId = UuidValue.fromString('0b9e3f2a-4c1d-4e8f-9a7b-1c2d3e4f5a6b');

/// "desk" as a MessagePack fixstr.
final Uint8List _desk = Uint8List.fromList([0xA4, 0x64, 0x65, 0x73, 0x6B]);

Uint8List _hex(String text) {
  final clean = text.replaceAll(' ', '');
  return Uint8List.fromList([
    for (var i = 0; i < clean.length; i += 2)
      int.parse(clean.substring(i, i + 2), radix: 16),
  ]);
}

Future<void> _pump() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.microtask(() {});
  }
}

SessionFrame _frame(FrameType type, Uint8List payload) => FrameCodec.tryRead(
  FrameBytes.encode(SessionFrame(type, payload)),
  SessionTransportKind.webSocket,
  SessionLimits.messagePayload,
).frame!;

SessionFrame _payloadFrame(
  FrameType type,
  WireReason Function(void Function(Uint8List bytes) take) write,
) {
  Uint8List? payload;
  expect(write((bytes) => payload = bytes), WireReason.none);
  return _frame(type, payload!);
}

Uint8List _openBytes() => FrameBytes.encodePayload(
  FrameType.open,
  _codec,
  (take) => ProtocolCodec.writeOpen(
    _codec,
    Open('v1/items/get/{id}', [OpenParameter('id', UuidSlotValue(_itemId))]),
    take,
  ),
);

Future<void> _handshake(MemoryPort port, DuplexSession duplex) async {
  final client = SessionClient(
    transport: duplex,
    options: SessionClientOptions(
      catalogVersion: '2.1',
      enableAutoRefresh: false,
    ),
    tokens: (_) async => 'member',
  );
  final ready = client.handshake();
  expect((await port.next()).frame!.type, FrameType.hello);
  expect((await port.next()).frame!.type, FrameType.authenticate);
  port
    ..deliverFrame(
      0,
      _payloadFrame(
        FrameType.hello,
        (take) => ProtocolCodec.writeHello(_codec, const Hello('2.1'), take),
      ),
    )
    ..deliverFrame(
      0,
      _payloadFrame(
        FrameType.authenticated,
        (take) => ProtocolCodec.writeAuthenticated(
          _codec,
          const Authenticated(300 * 1000 * 1000),
          take,
        ),
      ),
    );
  await ready;
  expect(duplex.closeCode, isNull);
}

Future<SessionFrame> _read(DuplexStream stream) async {
  final read = await SessionFrames.read(stream, SessionTransportKind.webSocket);
  expect(read.frame, isNotNull, reason: 'the stream ended');
  return read.frame!;
}

void main() {
  late MemoryPort port;
  late DuplexSession duplex;

  setUp(() {
    port = MemoryPort();
    duplex = bindWebSocketSession(port: port, codec: _codec);
  });

  tearDown(() => duplex.close(SessionCloseCode.done));

  group('OT-SES-923: ids that wait for the answer to a RESET', () {
    /// A call whose OPEN is written and read back.
    Future<DuplexStream> openCall() async {
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      return stream;
    }

    /// Resets [count] calls with `frame-error` and reads the RESET frames back: [count] ids wait for an answer.
    Future<List<int>> holdIds(int count) async {
      final ids = <int>[];
      for (var i = 0; i < count; i++) {
        final stream = await openCall();
        await stream.reset(StreamResetCode.frameError);
        final sent = await port.next();
        expect(sent.frame!.type, FrameType.reset);
        ids.add(sent.streamId);
      }
      return ids;
    }

    test('ws-client-reset-awaiting-answer-cap-closes-overloaded: 1,024 resets that nobody answers are held, the RESET that would make the 1,025th is not sent and the session closes overloaded', () async {
      await _handshake(port, duplex);
      await holdIds(1024);
      expect(duplex.closeCode, isNull);
      final stream = await openCall();
      await stream.reset(StreamResetCode.frameError);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(port.closes, [(4007, 'overloaded')]);
      expect(port.takeNow(), isNull, reason: 'the 1,025th RESET is not sent');
    });

    test('a RESET that answers a peer RESET holds no id: at 1,024 held, answering a peer RESET leaves the session open and the next local RESET still closes overloaded', () async {
      await _handshake(port, duplex);
      await holdIds(1024);
      await openCall();
      port.deliverFrame(1025, SessionFrame.reset(StreamResetCode.refused));
      final answer = await port.next();
      expect(answer.streamId, 1025);
      expect(answer.frame!.type, FrameType.reset);
      expect(
        StreamResetCode.fromByte(answer.frame!.resetCode!),
        StreamResetCode.cancel,
      );
      expect(duplex.closeCode, isNull);
      final over = await openCall();
      await over.reset(StreamResetCode.frameError);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(port.takeNow(), isNull);
    });

    // `ws-client-reset-after-the-terminal-frame-of-an-open-record-holds-no-id` (the call of a record: the client direction is open
    // when the server's PROBLEM, outside OT-SES-401, ends the other one), and the same with the client direction ended: that stream
    // is over, and the RESET that this binding writes for it all the same is dropped by the peer (OT-SES-342, OT-SES-922).
    for (final (name, clientEnds) in [
      (
        'ws-client-reset-after-the-terminal-frame-of-an-open-record-holds-no-id: a reset after the peer\'s terminal frame waits for nothing, so more than 1,024 of them leave the session open',
        false,
      ),
      (
        'a stream that is over is reset all the same, the RESET holds no id, and more than 1,024 of them leave the session open',
        true,
      ),
    ]) {
      test(name, () async {
        await _handshake(port, duplex);
        final problem = _payloadFrame(
          FrameType.problem,
          (take) => ProtocolCodec.writeProblem(
            _codec,
            const Problem(
              status: 418,
              title: 'teapot',
              type: 'https://opentransport.dev/problems/teapot',
            ),
            take,
          ),
        );
        for (var i = 0; i < 1025; i++) {
          final stream = await openCall();
          if (clientEnds) {
            await stream.write(FrameBytes.encode(SessionFrame.end));
            await port.next();
          }
          port.deliverFrame(i + 1, problem);
          await _pump();
          await stream.reset(StreamResetCode.frameError);
          expect((await port.next()).frame!.type, FrameType.reset);
        }
        expect(duplex.closeCode, isNull);
        final next = await openCall();
        port
          ..deliverFrame(1026, _frame(FrameType.message, _desk))
          ..deliverFrame(1026, SessionFrame.end);
        expect((await _read(next)).type, FrameType.message);
      });
    }

    test('an answer frees a place in the count: with 1,024 held, the answer of one lets the next RESET go and the one after closes the session', () async {
      await _handshake(port, duplex);
      final ids = await holdIds(1024);
      port.deliverFrame(ids.first, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      final stream = await openCall();
      await stream.reset(StreamResetCode.frameError);
      expect((await port.next()).frame!.type, FrameType.reset);
      expect(duplex.closeCode, isNull);
      final last = await openCall();
      await last.reset(StreamResetCode.frameError);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(port.takeNow(), isNull);
    });

    test('the peer\'s terminal frame of the direction that was reset also frees the id', () async {
      await _handshake(port, duplex);
      final ids = await holdIds(1024);
      port.deliverFrame(ids[10], SessionFrame.end);
      await _pump();
      final stream = await openCall();
      await stream.reset(StreamResetCode.frameError);
      expect((await port.next()).frame!.type, FrameType.reset);
      expect(duplex.closeCode, isNull);
    });

    test('the frames of an id that waits are discarded and charge nothing: more than the whole budget of them leaves the session open', () async {
      await _handshake(port, duplex);
      final ids = await holdIds(2);
      final big = Uint8List(SessionLimits.messagePayload - 64);
      // 6 x (4 MiB - 64 + 64) is 24 MiB, over the 16 MiB budget, if these frames were held.
      for (var i = 0; i < 6; i++) {
        port.deliverFrame(ids[i % 2], _frame(FrameType.message, big));
        await _pump();
      }
      expect(duplex.closeCode, isNull);
      expect(
        port.takeNow(),
        isNull,
        reason: 'a frame of such an id is not answered',
      );
    });

    test('a frame above the message limit for an id that waits is discarded too: the session stays, and no second RESET is sent', () async {
      await _handshake(port, duplex);
      final ids = await holdIds(1);
      for (var i = 0; i < 2; i++) {
        port.deliver(
          WebSocketBinary(
            WebsocketMessage.write(
              ids.single,
              SessionFrame(
                FrameType.message,
                Uint8List(SessionLimits.messagePayload + 1),
              ),
            ),
          ),
        );
        await _pump();
      }
      expect(duplex.closeCode, isNull);
      expect(port.takeNow(), isNull);
    });

    test('the buffers of a stream go back to the budget when it is reset: after a 4 MiB MESSAGE was queued and the stream reset, four streams fill the whole 16 MiB, which they cannot if the first 4 MiB were still held', () async {
      await _handshake(port, duplex);
      final held = await openCall();
      final big = Uint8List(SessionLimits.messagePayload - 64);
      port.deliverFrame(1, _frame(FrameType.message, big));
      await _pump();
      await held.reset(StreamResetCode.cancel);
      expect((await port.next()).frame!.type, FrameType.reset);
      // The streams are opened first: an OPEN that the session sends is charged too (OT-SES-930), and the budget is about to be full.
      for (var i = 0; i < 5; i++) {
        await openCall();
      }
      // Four frames of payload 4 MiB - 64, charged 4 MiB each, are exactly the budget, and none is read.
      for (var i = 0; i < 4; i++) {
        port.deliverFrame(i + 2, _frame(FrameType.message, big));
        await _pump();
        expect(duplex.closeCode, isNull, reason: 'stream ${i + 2}');
      }
      // One byte more passes it: so the first 4 MiB are not held.
      port.deliverFrame(6, _frame(FrameType.message, Uint8List(1)));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.overloaded);
    });

    test('a terminal frame that is too large for an id that waits is the terminal frame all the same: it frees the id', () async {
      await _handshake(port, duplex);
      final ids = await holdIds(1024);
      port.deliver(
        WebSocketBinary(
          WebsocketMessage.write(
            ids.first,
            SessionFrame(
              FrameType.problem,
              Uint8List(SessionLimits.problemPayload + 1),
            ),
          ),
        ),
      );
      await _pump();
      expect(duplex.closeCode, isNull);
      final stream = await openCall();
      await stream.reset(StreamResetCode.frameError);
      expect((await port.next()).frame!.type, FrameType.reset);
      expect(duplex.closeCode, isNull);
      // The freed id is now over: a MESSAGE for it closes the session protocol-violation (OT-SES-910).
      port.deliverFrame(ids.first, _frame(FrameType.message, _desk));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });

    group(
      'hostile wire sequences on a waiting id close protocol-violation',
      () {
        for (final (label, wire) in [
          ('non-shortest stream id (MESSAGE)', '40 01 11 00'),
          (
            'non-shortest stream id (oversized MESSAGE)',
            '40 01 11 80 40 00 01',
          ),
          ('non-shortest length varint', '01 11 40 00'),
          ('unknown frame type', '01 99 00'),
          ('unknown frame type (oversized)', '01 99 80 40 00 01'),
          ('RESET length 0', '01 20 00'),
          ('RESET length 2', '01 20 02 00 00'),
          ('RESET oversized', '01 20 80 40 00 01'),
          ('END length 1', '01 12 01 00'),
          ('END oversized', '01 12 80 40 00 01'),
          ('truncated payload', '01 11 02 00'),
          ('END trailing byte', '01 12 00 00'),
          ('RESET trailing byte', '01 20 01 00 00'),
          ('frameTooLarge on control stream 0', '00 01 80 00 40 01'),
          ('frameTooLarge on never-opened id 9', '09 11 80 40 00 01'),
        ]) {
          test(label, () async {
            await _handshake(port, duplex);
            final ids = await holdIds(1);
            expect(ids.single, 1);
            port.deliver(WebSocketBinary(_hex(wire)));
            await duplex.whenClosed;
            expect(duplex.closeCode, SessionCloseCode.protocolViolation);
          });
        }

        test('frameTooLarge on a post-freed id (after answering RESET) closes protocol-violation', () async {
          await _handshake(port, duplex);
          final ids = await holdIds(1);
          port.deliverFrame(
            ids.single,
            SessionFrame.reset(StreamResetCode.cancel),
          );
          await _pump();
          expect(duplex.closeCode, isNull);
          port.deliver(WebSocketBinary(_hex('01 11 80 40 00 01')));
          await duplex.whenClosed;
          expect(duplex.closeCode, SessionCloseCode.protocolViolation);
        });

        test('frameTooLarge on a post-freed id (after oversized PROBLEM) closes protocol-violation', () async {
          await _handshake(port, duplex);
          final ids = await holdIds(1);
          port.deliver(
            WebSocketBinary(
              WebsocketMessage.write(
                ids.single,
                SessionFrame(
                  FrameType.problem,
                  Uint8List(SessionLimits.problemPayload + 1),
                ),
              ),
            ),
          );
          await _pump();
          expect(duplex.closeCode, isNull);
          port.deliver(WebSocketBinary(_hex('01 11 80 40 00 01')));
          await duplex.whenClosed;
          expect(duplex.closeCode, SessionCloseCode.protocolViolation);
        });
      },
    );

    test('at 1,024 waiting ids, a peer-induced frameTooLarge on stream 1,025 closes overloaded without sending a 1,025th RESET', () async {
      await _handshake(port, duplex);
      await holdIds(1024);
      final stream = await openCall();
      port.deliver(
        WebSocketBinary(
          WebsocketMessage.write(
            1025,
            SessionFrame(
              FrameType.message,
              Uint8List(SessionLimits.messagePayload + 1),
            ),
          ),
        ),
      );
      await duplex.whenClosed;
      expect(stream.refusal, StreamResetCode.tooLarge);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(port.closes, [(4007, 'overloaded')]);
      expect(port.takeNow(), isNull, reason: 'no 1,025th RESET is sent');
    });

    test('a RESET of the peer that crosses ours is the answer of ours and is not answered again', () async {
      await _handshake(port, duplex);
      final ids = await holdIds(1);
      port.deliverFrame(ids.single, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(port.takeNow(), isNull, reason: 'an answer is never answered');
      // The id is over: another RESET for it is dropped (OT-SES-922), a frame that is no RESET closes the session (OT-SES-910).
      port.deliverFrame(ids.single, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      expect(duplex.closeCode, isNull);
      port.deliverFrame(ids.single, SessionFrame.end);
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });
  });
}
