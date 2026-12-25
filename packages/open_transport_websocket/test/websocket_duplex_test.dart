import 'dart:async';
import 'dart:io';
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

/// The bytes of the recorded frame in test/captures/[name]: one line of hex, two digits a byte.
Uint8List _capturedBytes(String name) {
  final hex = File('test/captures/$name').readAsStringSync().trim();
  expect(hex, matches(RegExp(r'^([0-9a-f]{2})+$')), reason: name);
  return Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

Future<String> _member(bool forceRefresh) async => 'member';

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

/// Runs the server half of the handshake on [port] and returns the client once it is ready.
///
/// [tokens] is the client's token provider, `member` for every call by default; null is an anonymous
/// session (OT-SES-226). [authenticateToken] receives the token the client sent in `AUTHENTICATE`.
Future<SessionClient> _handshake(
  MemoryPort port,
  DuplexSession duplex, {
  AccessTokenProvider? tokens = _member,
  void Function(String? token)? authenticateToken,
  int expiresInMicroseconds = 300 * 1000 * 1000,
}) async {
  final client = SessionClient(
    transport: duplex,
    options: SessionClientOptions(
      catalogVersion: '2.1',
      enableAutoRefresh: false,
    ),
    tokens: tokens,
  );
  final ready = client.handshake();
  final hello = await port.next();
  expect(hello.streamId, 0);
  expect(hello.frame!.type, FrameType.hello);
  final authenticate = await port.next();
  expect(authenticate.streamId, 0);
  expect(authenticate.frame!.type, FrameType.authenticate);
  if (authenticateToken != null) {
    final read = ProtocolCodec.readAuthenticate(
      _codec,
      authenticate.frame!.payload,
    );
    expect(read.reason, WireReason.none);
    authenticateToken(read.value!.token);
  }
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
          Authenticated(expiresInMicroseconds),
          take,
        ),
      ),
    );
  await ready;
  expect(duplex.closeCode, isNull);
  return client;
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

  group('OT-SES-900, OT-SES-901: stream id and one frame per message', () {
    test(
      'the handshake and a unary call round trip as WebsocketMessage',
      () async {
        await _handshake(port, duplex);
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        final open = await port.next();
        expect(open.streamId, 1);
        expect(open.frame!.type, FrameType.open);
        port
          ..deliverFrame(1, _frame(FrameType.message, _desk))
          ..deliverFrame(1, SessionFrame.end);
        final message = await _read(stream);
        expect(message.type, FrameType.message);
        expect(message.payload, _desk);
        expect((await _read(stream)).type, FrameType.end);
        expect(await stream.read(), isNull);
        await stream.write(FrameBytes.encode(SessionFrame.end));
        final end = await port.next();
        expect(end.streamId, 1);
        expect(end.frame!.type, FrameType.end);
        expect(duplex.closeCode, isNull);
      },
    );

    test(
      'every message is the varint stream id then one frame, with no magic',
      () async {
        await _handshake(port, duplex);
        final first = await duplex.openStream();
        await first.write(_openBytes());
        final raw = await port.nextRaw();
        expect(raw[0], 0x01, reason: 'stream id 1 in its shortest form');
        expect(raw[1], FrameType.open.wire);
        expect(raw.length, greaterThan(2));
        expect(
          raw.sublist(0, 2),
          isNot([0x4D, 0x57]),
          reason: 'the MW frame v3 magic 0x574D is little-endian on the wire',
        );
      },
    );

    test('an operation stream takes the next id at its first write', () async {
      await _handshake(port, duplex);
      final opened = await duplex.openStream();
      final later = await duplex.openStream();
      await later.write(_openBytes());
      await opened.write(_openBytes());
      expect((await port.next()).streamId, 1);
      expect((await port.next()).streamId, 2);
    });
  });

  group('OT-SES-900: a message that is not a session message closes protocol-violation', () {
    Future<void> refused(WebSocketEvent event) async {
      await _handshake(port, duplex);
      port.deliver(event);
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(port.closes, [(4001, 'protocol-violation')]);
    }

    test(
      'an MW-v3 message (magic 0x574D) is refused, not read as a frame',
      () async {
        // One whole MW frame v3, the bytes the previous format's own writer produced
        // (test/captures/mw-frame-v3-unary-request.hex; test/captures/README.md says how they were
        // recorded and what each claim rests on).
        // Read as OT-SES-900 the magic is the shortest two-byte varint of stream 3415; `03 01 01`
        // after it happens to be a whole three-byte frame (type 3, length 1, one payload byte) and the
        // rest of the message is trailing bytes (`FrameReason.frameLength`). The message is refused
        // at the frame, before any stream lookup, and nothing of it is interpreted.
        final mwFrameV3 = _capturedBytes('mw-frame-v3-unary-request.hex');
        expect(mwFrameV3.sublist(0, 3), [0x4D, 0x57, 0x03]);
        final read = WebsocketMessage.tryRead(
          mwFrameV3,
          SessionLimits.messagePayload,
        );
        expect(read.reason, FrameReason.frameLength);
        expect(read.frame, isNull);
        await refused(WebSocketBinary(mwFrameV3));
      },
    );

    test('a text message', () => refused(const WebSocketText()));

    test('a stream id that is not in its shortest form', () async {
      final frame = FrameBytes.encode(SessionFrame.drain);
      await refused(
        WebSocketBinary(Uint8List.fromList([0x40, 0x00, ...frame])),
      );
    });

    test('a message that ends inside the frame', () async {
      final whole = WebsocketMessage.write(0, _frame(FrameType.message, _desk));
      await refused(
        WebSocketBinary(Uint8List.sublistView(whole, 0, whole.length - 1)),
      );
    });

    test('bytes after the frame', () async {
      final whole = WebsocketMessage.write(0, SessionFrame.drain);
      await refused(WebSocketBinary(Uint8List.fromList([...whole, 0x00])));
    });

    test('a RESET on the control stream', () async {
      await refused(
        WebSocketBinary(
          WebsocketMessage.write(0, SessionFrame.reset(StreamResetCode.cancel)),
        ),
      );
    });

    test('a frame for an id the client never opened', () async {
      await refused(
        WebSocketBinary(
          WebsocketMessage.write(1, _frame(FrameType.message, _desk)),
        ),
      );
    });

    test('a frame for a stream that is over (OT-SES-910)', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await stream.write(FrameBytes.encode(SessionFrame.end));
      port
        ..deliverFrame(1, SessionFrame.end)
        ..deliverFrame(1, _frame(FrameType.message, _desk));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });

    test(
      'a malformed WebSocket frame',
      () => refused(const WebSocketMalformed()),
    );

    test(
      'a message above the largest session message closes overloaded',
      () async {
        await _handshake(port, duplex);
        port.deliver(const WebSocketTooLarge());
        await duplex.whenClosed;
        expect(duplex.closeCode, SessionCloseCode.overloaded);
        expect(port.closes, [(4007, 'overloaded')]);
      },
    );
  });

  group('OT-SES-920: RESET', () {
    test(
      'a peer RESET is answered with RESET cancel and ends both directions',
      () async {
        await _handshake(port, duplex);
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
        final pending = stream.read();
        port.deliverFrame(1, SessionFrame.reset(StreamResetCode.overloaded));
        expect(await pending, isNull);
        expect(stream.peerReset, StreamResetCode.overloaded);
        await _pump();
        final answer = port.takeNow();
        expect(
          answer,
          isNotNull,
          reason: 'the client did not answer the RESET',
        );
        expect(answer!.streamId, 1);
        expect(answer.frame!.type, FrameType.reset);
        expect(answer.frame!.resetCode, StreamResetCode.cancel.wire);
        await stream.write(FrameBytes.encode(SessionFrame.end));
        expect(duplex.closeCode, isNull);
      },
    );

    test(
      'a RESET code the table does not hold is internal-error (OT-SES-921)',
      () async {
        await _handshake(port, duplex);
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
        port.deliver(
          WebSocketBinary(
            Uint8List.fromList([0x01, FrameType.reset.wire, 0x01, 0x7F]),
          ),
        );
        expect(await stream.read(), isNull);
        expect(stream.peerReset, StreamResetCode.internalError);
      },
    );

    test('after a local RESET the id is discarded until the answer, then it is over', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      await stream.reset(StreamResetCode.cancel);
      final sent = await port.next();
      expect(sent.streamId, 1);
      expect(sent.frame!.type, FrameType.reset);
      port
        ..deliverFrame(1, _frame(FrameType.message, _desk))
        ..deliverFrame(1, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      expect(duplex.closeCode, isNull);
      port.deliverFrame(1, _frame(FrameType.message, _desk));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });

    test('a stream reset before its first write sends nothing', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.reset(StreamResetCode.cancel);
      final next = await duplex.openStream();
      await next.write(_openBytes());
      final open = await port.next();
      expect(open.streamId, 1);
      expect(open.frame!.type, FrameType.open);
    });
  });

  group('ws-stream-ids (OT-SES-900, OT-SES-901, OT-SES-910)', () {
    test('ws-stream-ids: operation streams take the ids 1, 2 in the order the client opens them, and their frames interleave', () async {
      await _handshake(port, duplex);
      final first = await duplex.openStream();
      final second = await duplex.openStream();
      await first.write(_openBytes());
      await second.write(_openBytes());
      expect((await port.next()).streamId, 1);
      expect((await port.next()).streamId, 2);
      // The answers interleave: the end of the second call comes first.
      port
        ..deliverFrame(2, _frame(FrameType.message, _desk))
        ..deliverFrame(1, _frame(FrameType.message, _desk))
        ..deliverFrame(2, SessionFrame.end)
        ..deliverFrame(1, SessionFrame.end);
      expect((await _read(second)).type, FrameType.message);
      expect((await _read(second)).type, FrameType.end);
      expect((await _read(first)).type, FrameType.message);
      expect((await _read(first)).type, FrameType.end);
      expect(duplex.closeCode, isNull);
    });
  });

  group('OT-SES-910, OT-SES-920: ends and resets of one id', () {
    /// Opens stream 1 and takes its OPEN off the wire.
    Future<DuplexStream> opened() async {
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      expect((await port.next()).streamId, 1);
      return stream;
    }

    test('a frame after the peer END on a half-open stream resets it frame-error; the session stays', () async {
      final stream = await opened();
      port
        ..deliverFrame(1, SessionFrame.end)
        ..deliverFrame(1, _frame(FrameType.message, _desk));
      await _pump();
      final reset = port.takeNow();
      expect(reset, isNotNull, reason: 'the client sent no RESET');
      expect(reset!.streamId, 1);
      expect(reset.frame!.type, FrameType.reset);
      expect(reset.frame!.resetCode, StreamResetCode.frameError.wire);
      // The binding refused the frame: the stream's refusal, not a reset by the peer.
      expect(stream.refusal, StreamResetCode.frameError);
      expect(stream.peerReset, isNull);
      expect(duplex.closeCode, isNull);
    });

    test('a reset that the caller asked for is no refusal, whatever frame follows (issue 98)', () async {
      final stream = await opened();
      await stream.reset(StreamResetCode.cancel);
      port.deliver(
        WebSocketBinary(
          WebsocketMessage.write(
            1,
            SessionFrame(
              FrameType.message,
              Uint8List(SessionLimits.messagePayload + 1),
            ),
          ),
        ),
      );
      await _pump();
      expect(stream.refusal, isNull);
      expect(stream.peerReset, isNull);
    });

    test('after a local RESET the peer terminal frame forgets the id; a later frame is unknown-stream', () async {
      final stream = await opened();
      await stream.reset(StreamResetCode.cancel);
      expect(port.takeNow()?.frame?.type, FrameType.reset);
      port.deliverFrame(1, SessionFrame.end);
      await _pump();
      expect(duplex.closeCode, isNull);
      port.deliverFrame(1, _frame(FrameType.message, _desk));
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });

    test(
      'a reset after the peer END forgets the id at once: no answer is owed',
      () async {
        final stream = await opened();
        port.deliverFrame(1, SessionFrame.end);
        await _pump();
        expect((await _read(stream)).type, FrameType.end);
        await stream.reset(StreamResetCode.cancel);
        expect(port.takeNow()?.frame?.type, FrameType.reset);
        port.deliverFrame(1, _frame(FrameType.message, _desk));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      },
    );
  });

  group('OT-SES-930: buffers', () {
    test('every frame held is charged its payload plus 64 bytes: frames of one byte close the session overloaded far below 16 MiB of payload (OT-SES-930)', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      // 16 MiB of payload would be 16 million frames of one byte; each held frame also costs 64 bytes, so about 250,000 are
      // enough. A frame of the stream's own cap does not matter here: the budget of the session is what runs out.
      final frame = _frame(FrameType.message, Uint8List(1));
      var delivered = 0;
      while (duplex.closeCode == null && delivered < 400000) {
        port.deliverFrame(1, frame);
        delivered++;
        // One turn of the microtask queue: the port hands the frame to the session before the next one is delivered.
        await Future<void>.value();
      }
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      // A held frame of one byte is charged 1 + 64 = 65 bytes: 258,111 of them are 16,777,215 bytes, and the next one passes the
      // 16 MiB of the budget.
      expect(delivered, 16 * 1024 * 1024 ~/ 65 + 1);
    });

    test('a stream past the message limit is reset overloaded', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      final half = Uint8List(SessionLimits.messagePayload ~/ 2);
      for (var i = 0; i < 3; i++) {
        port.deliverFrame(1, _frame(FrameType.message, half));
      }
      final reset = await port.next();
      expect(reset.streamId, 1);
      expect(reset.frame!.resetCode, StreamResetCode.overloaded.wire);
      expect(await stream.read(), isNull);
      expect(stream.refusal, StreamResetCode.overloaded);
      expect(stream.peerReset, isNull);
      expect(duplex.closeCode, isNull);
    });

    test(
      'one message at the limit is taken by an empty stream, header included',
      () async {
        await _handshake(port, duplex);
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
        final payload = Uint8List(SessionLimits.messagePayload);
        port.deliverFrame(1, _frame(FrameType.message, payload));
        final message = await _read(stream);
        expect(message.payload.length, SessionLimits.messagePayload);
        expect(port.takeNow(), isNull, reason: 'the client reset the stream');
        expect(duplex.closeCode, isNull);
      },
    );

    test('control frames past 16 KiB buffered close overloaded', () async {
      final chunk = Uint8List(10 * 1024);
      port
        ..deliverFrame(0, _frame(FrameType.hello, chunk))
        ..deliverFrame(0, _frame(FrameType.hello, chunk));
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(port.closes, [(4007, 'overloaded')]);
    });

    test('a session past 16 MiB buffered closes overloaded: four frames of payload 4 MiB - 64 are within it, and a fifth frame of one byte passes it', () async {
      await _handshake(port, duplex);
      final big = Uint8List(SessionLimits.messagePayload - 64);
      // Five streams are opened first: a frame that the session sends is held and charged too.
      for (var id = 1; id <= 5; id++) {
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
      }
      for (var id = 1; id <= 4; id++) {
        port.deliverFrame(id, _frame(FrameType.message, big));
        await _pump();
        expect(
          duplex.closeCode,
          isNull,
          reason: 'frame $id is within the budget',
        );
      }
      // 16 MiB are held, exactly: a frame of one byte (65 bytes) passes the budget.
      port.deliverFrame(5, _frame(FrameType.message, Uint8List(1)));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.overloaded);
    });
  });

  group('issue 68 and 69: budgets and refusals', () {
    test('a MESSAGE above the message limit resets that stream too-large; the session stays', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      port.deliver(
        WebSocketBinary(
          WebsocketMessage.write(
            1,
            SessionFrame(
              FrameType.message,
              Uint8List(SessionLimits.messagePayload + 1),
            ),
          ),
        ),
      );
      final reset = await port.next();
      expect(reset.streamId, 1);
      expect(reset.frame!.resetCode, StreamResetCode.tooLarge.wire);
      expect(await stream.read(), isNull);
      expect(stream.peerReset, isNull);
      // The frame was refused by the binding: that is the refusal of the stream, not a reset by the peer.
      expect(stream.refusal, StreamResetCode.tooLarge);
      expect(
        (await SessionFrames.read(
          stream,
          SessionTransportKind.webSocket,
        )).refused,
        isTrue,
      );
      expect(duplex.closeCode, isNull);
    });

    for (final (status, code) in [
      (401, StreamResetCode.cancel),
      (413, StreamResetCode.tooLarge),
    ]) {
      test(
        'a PROBLEM $status then a RESET ${code.reason} before the read: the PROBLEM is read first (OT-SES-332, OT-SES-340)',
        () async {
          final stream = await duplex.openStream();
          await stream.write(_openBytes());
          await port.next();
          port
            ..deliverFrame(
              1,
              _payloadFrame(
                FrameType.problem,
                (take) => ProtocolCodec.writeProblem(
                  _codec,
                  Problem(
                    status: status,
                    title: status == 401
                        ? 'unauthenticated'
                        : 'payload-too-large',
                    type: 'https://opentransport.dev/problems/x',
                  ),
                  take,
                ),
              ),
            )
            ..deliverFrame(1, SessionFrame.reset(code));
          await _pump();
          final problem = await _read(stream);
          expect(problem.type, FrameType.problem);
          expect(
            ProtocolCodec.readProblem(_codec, problem.payload).value!.status,
            status,
          );
          expect(await stream.read(), isNull);
          expect(stream.peerReset, code);
          expect(duplex.closeCode, isNull);
        },
      );
    }

    test('whenPeerReset: the peer END is no reset, a RESET after it completes it with the code (OT-SES-920, issue 98)', () async {
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      var completed = false;
      unawaited(stream.whenPeerReset.then((_) => completed = true));
      port.deliverFrame(1, SessionFrame.end);
      await _pump();
      // On the WebSocket the peer's END is a frame, and its direction is over after it.
      expect((await _read(stream)).type, FrameType.end);
      expect(await stream.read(), isNull);
      expect(completed, isFalse);
      port.deliverFrame(1, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      expect(
        await stream.whenPeerReset.timeout(const Duration(seconds: 2)),
        StreamResetCode.cancel,
      );
      expect(stream.peerReset, StreamResetCode.cancel);
    });

    // Four near-4 MiB streams the client gives up on, then one 4 MiB message: the budget must be whole again.
    Future<void> expectBudgetReturned(
      Future<void> Function(int id, DuplexStream stream, Uint8List big) giveUp,
    ) async {
      // Below the stream cap with the frames after it, so only the session budget is in play.
      final big = Uint8List(SessionLimits.messagePayload - 1024);
      for (var id = 1; id <= 4; id++) {
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
        await giveUp(id, stream, big);
      }
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      port.deliverFrame(5, _frame(FrameType.message, big));
      await _pump();
      expect(duplex.closeCode, isNull, reason: 'budget leaked');
      expect((await _read(stream)).payload.length, big.length);
    }

    test(
      'a PROBLEM then RESET that the client resets unread gives its bytes back (round 3)',
      () => expectBudgetReturned((id, stream, big) async {
        port
          ..deliverFrame(id, _frame(FrameType.message, big))
          ..deliverFrame(
            id,
            _payloadFrame(
              FrameType.problem,
              (take) => ProtocolCodec.writeProblem(
                _codec,
                const Problem(
                  status: 404,
                  title: 'not-found',
                  type: 'https://opentransport.dev/problems/not-found',
                ),
                take,
              ),
            ),
          )
          ..deliverFrame(id, SessionFrame.reset(StreamResetCode.cancel));
        await _pump();
        await stream.reset(StreamResetCode.cancel);
      }),
    );

    test(
      'a channel that refuses a frame queued before END and RESET gives the bytes back (round 3)',
      () => expectBudgetReturned((id, stream, big) async {
        final channel = SessionClientChannel(
          stream: stream,
          codec: _codec,
          transport: SessionTransportKind.webSocket,
          pushOperations: const {'v1/items/notify'},
        );
        port
          ..deliverFrame(id, _frame(FrameType.message, Uint8List(1)))
          ..deliverFrame(id, _frame(FrameType.message, big))
          ..deliverFrame(id, SessionFrame.end)
          ..deliverFrame(id, SessionFrame.reset(StreamResetCode.cancel));
        await _pump();
        expect((await channel.read()).refused, isTrue);
      }),
    );

    test('a peer RESET gives back the bytes its stream held', () async {
      await _handshake(port, duplex);
      final big = Uint8List(SessionLimits.messagePayload - 64);
      for (var id = 1; id <= 4; id++) {
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
        port
          ..deliverFrame(id, _frame(FrameType.message, big))
          ..deliverFrame(id, SessionFrame.reset(StreamResetCode.cancel));
        // The client answers RESET cancel: its own direction had not ended (OT-SES-920).
        expect((await port.next()).frame!.type, FrameType.reset);
      }
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      port.deliverFrame(5, _frame(FrameType.message, big));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect((await _read(stream)).payload.length, big.length);
    });

    test('bytes queued to send count toward the session budget: four writes of payload 4 MiB - 64 (plus 64) fill it, a fifth of one byte is refused', () async {
      await _handshake(port, duplex);
      port.stall = Completer<void>();
      final big = Uint8List(SessionLimits.messagePayload - 64);
      final writes = <Future<void>>[];
      for (var i = 0; i < 4; i++) {
        final stream = await duplex.openStream();
        writes.add(
          stream.write(FrameBytes.encode(SessionFrame(FrameType.message, big))),
        );
        await _pump();
        expect(
          duplex.closeCode,
          isNull,
          reason: 'write $i is within the budget',
        );
      }
      // 16 MiB are held, exactly: a frame of one byte (65 bytes) passes the budget.
      final stream = await duplex.openStream();
      final refused = expectLater(
        stream.write(
          FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(1))),
        ),
        throwsStateError,
      );
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      await refused;
      port.stall!.complete();
      await Future.wait(writes);
    });

    test('a datagram closes the session protocol-violation', () async {
      await _handshake(port, duplex);
      await duplex.sendDatagram(Uint8List(1));
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(port.closes, [(4001, 'protocol-violation')]);
    });

    test(
      'cancelPending ends a pending read with null and sets no close code',
      () async {
        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        await port.next();
        final read = stream.read();
        duplex.cancelPending();
        expect(await read, isNull);
        expect(duplex.closeCode, isNull);
      },
    );

    test('a write after the session closed throws StateError', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await duplex.close(SessionCloseCode.done);
      await expectLater(stream.write(_openBytes()), throwsStateError);
      await expectLater(duplex.openStream(), throwsStateError);
    });
  });

  group('section 4.7 and OT-SES-941: close', () {
    test(
      'a session close sends 1000 done, or 4000 plus the code with its name',
      () async {
        await _handshake(port, duplex);
        await duplex.close(SessionCloseCode.done);
        expect(port.closes, [(1000, 'done')]);
        final other = MemoryPort();
        final second = bindWebSocketSession(port: other, codec: _codec);
        await second.close(SessionCloseCode.authExpired);
        expect(other.closes, [(4004, 'auth-expired')]);
      },
    );

    // OT-SES-242: the four scenarios `client-reads-a-close-with-no-reason-as-going-away` (a close frame with the code 1000 and an
    // empty reason, and one with no status code), `client-reads-a-done-close`, `client-reads-a-close-whose-reason-is-not-its-name`
    // (4005 is going-away, its reason is not `done`) and `client-reads-a-code-outside-the-table` (4010). Each ends the streams of
    // the session at once and a stream opened afterwards fails (OT-SES-241).
    for (final (code, reason, expected) in [
      (null, '', SessionCloseCode.goingAway),
      (1000, '', SessionCloseCode.goingAway),
      (1000, 'done', SessionCloseCode.done),
      (4003, 'unauthenticated', SessionCloseCode.unauthenticated),
      (4009, 'subject-changed', SessionCloseCode.subjectChanged),
      (1000, 'going-away', SessionCloseCode.protocolViolation),
      (1001, 'going-away', SessionCloseCode.protocolViolation),
      (4005, 'done', SessionCloseCode.protocolViolation),
      (4010, '', SessionCloseCode.protocolViolation),
      (4010, 'x', SessionCloseCode.protocolViolation),
      (1005, '', SessionCloseCode.protocolViolation),
    ]) {
      test('a peer close $code "$reason" is ${expected.reason}', () async {
        await _handshake(port, duplex);
        final stream = await duplex.openStream();
        final pending = stream.read();
        await port.end(code, reason);
        await duplex.whenClosed;
        expect(duplex.closeCode, expected);
        expect(await pending, isNull);
        expect(port.closes, isEmpty);
        await expectLater(duplex.openStream(), throwsStateError);
      });
    }
  });

  group('OT-SES-940: silence', () {
    test(
      'pings keep a quiet session; 30 s with nothing closes it with no status',
      () async {
        final clock = ManualClock(DateTime.utc(2026));
        final quiet = MemoryPort();
        final session = bindWebSocketSession(
          port: quiet,
          codec: _codec,
          clock: clock,
        );
        for (var i = 0; i < 6; i++) {
          clock.advance(const Duration(seconds: 15));
          quiet.deliver(WebSocketPing(Uint8List(0)));
          await _pump();
        }
        clock.advance(const Duration(seconds: 15));
        quiet.deliver(const WebSocketPong());
        await _pump();
        clock.advance(const Duration(seconds: 29));
        expect(session.closeCode, isNull);
        expect(quiet.closes, isEmpty);
        clock.advance(const Duration(seconds: 1));
        await session.whenClosed;
        expect(session.closeCode, SessionCloseCode.goingAway);
        expect(quiet.closes, [(null, '')]);
      },
    );

    test('a message counts as something received', () async {
      final clock = ManualClock(DateTime.utc(2026));
      final quiet = MemoryPort();
      final session = bindWebSocketSession(
        port: quiet,
        codec: _codec,
        clock: clock,
      );
      clock.advance(const Duration(seconds: 20));
      quiet.deliverFrame(0, SessionFrame.drain);
      await _pump();
      clock.advance(const Duration(seconds: 20));
      expect(session.closeCode, isNull);
      clock.advance(const Duration(seconds: 10));
      expect(session.closeCode, SessionCloseCode.goingAway);
    });

    test('a port that cannot see pings arms no silence close', () async {
      final clock = ManualClock(DateTime.utc(2026));
      final blind = MemoryPort(observesControlFrames: false);
      final session = bindWebSocketSession(
        port: blind,
        codec: _codec,
        clock: clock,
      );
      clock.advance(const Duration(minutes: 5));
      expect(session.closeCode, isNull);
      await session.close(SessionCloseCode.done);
    });

    test(
      'a backward wall-clock step during plain silence still closes at 30 s',
      () async {
        final clock = ManualClock(DateTime.utc(2026));
        final quiet = MemoryPort();
        final session = bindWebSocketSession(
          port: quiet,
          codec: _codec,
          clock: clock,
        );
        clock
          ..advance(const Duration(seconds: 10))
          ..stepWallClock(const Duration(hours: -1))
          ..advance(const Duration(milliseconds: 19999));
        expect(session.closeCode, isNull);
        expect(quiet.closes, isEmpty);
        clock.advance(const Duration(milliseconds: 1));
        expect(session.closeCode, SessionCloseCode.goingAway);
        await session.whenClosed;
        expect(quiet.closes, [(null, '')]);
      },
    );

    test(
      'a forward wall-clock step on a healthy session does not close it early',
      () async {
        final clock = ManualClock(DateTime.utc(2026));
        final quiet = MemoryPort();
        final session = bindWebSocketSession(
          port: quiet,
          codec: _codec,
          clock: clock,
        );
        clock.advance(const Duration(seconds: 15));
        quiet.deliver(WebSocketPing(Uint8List(0)));
        await _pump();
        // Wall clock jumps forward an hour while the peer keeps pinging every 15 s.
        clock
          ..advance(const Duration(seconds: 5))
          ..stepWallClock(const Duration(hours: 1))
          ..advance(const Duration(seconds: 10));
        quiet.deliver(WebSocketPing(Uint8List(0)));
        await _pump();
        expect(session.closeCode, isNull);
        expect(quiet.closes, isEmpty);
        clock.advance(const Duration(seconds: 15));
        quiet.deliver(WebSocketPing(Uint8List(0)));
        await _pump();
        expect(session.closeCode, isNull);
        // Silence is still enforced 30 s after the last ping.
        clock.advance(const Duration(milliseconds: 29999));
        expect(session.closeCode, isNull);
        clock.advance(const Duration(milliseconds: 1));
        expect(session.closeCode, SessionCloseCode.goingAway);
        await session.whenClosed;
        expect(quiet.closes, [(null, '')]);
      },
    );

    test(
      'a clock that throws on re-arm keeps the earlier silence timer active',
      () async {
        final base = ManualClock(DateTime.utc(2026));
        final clock = _FailAfterSchedulesClock(base, allow: 1);
        final quiet = MemoryPort();
        final caught = <Object>[];
        await runZonedGuarded(() async {
          final session = bindWebSocketSession(
            port: quiet,
            codec: _codec,
            clock: clock,
          );
          base.advance(const Duration(seconds: 10));
          quiet.deliver(const WebSocketPong());
          await _pump();
          expect(caught, [isA<StateError>()]);
          expect(session.closeCode, isNull);
          // The earlier timer armed at t = 0 s must still fire at t = 30 s.
          base.advance(const Duration(milliseconds: 19999));
          expect(session.closeCode, isNull);
          base.advance(const Duration(milliseconds: 1));
          expect(session.closeCode, SessionCloseCode.goingAway);
          await session.whenClosed;
          expect(quiet.closes, [(null, '')]);
        }, (error, _) => caught.add(error));
      },
    );
  });

  group('OT-SES-226: an anonymous session on the fallback', () {
    test('a null token, a 401 on one stream keeps the session for a later call, and no REFRESH is sent', () async {
      String? sent = 'not read';
      final client = await _handshake(
        port,
        duplex,
        tokens: null,
        authenticateToken: (token) => sent = token,
        expiresInMicroseconds: 3600 * 1000 * 1000,
      );
      expect(sent, isNull);
      expect(client.lifetime, const Duration(hours: 1));

      // The operation the session may not open: the server's 401 ends that stream and nothing else.
      final refused = await duplex.openStream();
      await refused.write(_openBytes());
      final refusedOpen = await port.next();
      expect(refusedOpen.streamId, 1);
      port.deliverFrame(
        1,
        _payloadFrame(
          FrameType.problem,
          (take) => ProtocolCodec.writeProblem(
            _codec,
            ProblemCodes.unauthenticated,
            take,
          ),
        ),
      );
      final problem = await _read(refused);
      expect(problem.type, FrameType.problem);
      final body = ProtocolCodec.readProblem(_codec, problem.payload).value!;
      expect(body.status, 401);
      expect(body.title, 'unauthenticated');
      await refused.write(FrameBytes.encode(SessionFrame.end));
      expect((await port.next()).frame!.type, FrameType.end);
      expect(duplex.closeCode, isNull);

      // The session is usable: an operation the catalog marks anonymous is served.
      final allowed = await duplex.openStream();
      await allowed.write(
        FrameBytes.encodePayload(
          FrameType.open,
          _codec,
          (take) => ProtocolCodec.writeOpen(
            _codec,
            const Open('v1/public/welcome', []),
            take,
          ),
        ),
      );
      expect((await port.next()).streamId, 2);
      port
        ..deliverFrame(2, _frame(FrameType.message, _desk))
        ..deliverFrame(2, SessionFrame.end);
      expect((await _read(allowed)).payload, _desk);
      expect((await _read(allowed)).type, FrameType.end);
      expect(duplex.closeCode, isNull);

      // An anonymous session cannot be refreshed (OT-SES-250): the client writes no REFRESH.
      await expectLater(client.refreshAuthentication(), throwsStateError);
      expect(port.takeNow(), isNull);
    });
  });

  group('OT-SES-261, OT-SES-255: a refresh on the fallback', () {
    late SessionClient client;
    late Duration lifetime;
    final refreshed = <Duration>[];
    final failed = <Problem?>[];

    setUp(() async {
      var counter = 0;
      client = await _handshake(
        port,
        duplex,
        tokens: (_) async => 'token-${counter++}',
      );
      lifetime = client.lifetime!;
      refreshed.clear();
      failed.clear();
      client
        ..onAuthenticationRefreshed(refreshed.add)
        ..onAuthenticationRefreshFailed(failed.add);
    });

    /// Starts a refresh and returns what it ended with: its error, or null when it was accepted.
    Future<Object?> startRefresh() => client
        .refreshAuthentication()
        .then<Object?>((_) => null, onError: (Object error) => error);

    Future<void> expectRefreshWritten() async {
      final sent = await port.next();
      expect(sent.streamId, 0);
      expect(sent.frame!.type, FrameType.refresh);
    }

    test(
      'a close internal-error during a refresh ends it and changes nothing',
      () async {
        final outcome = startRefresh();
        await expectRefreshWritten();
        await port.end(4008, 'internal-error');
        expect(await outcome, isA<SessionCancelled>());
        expect(duplex.closeCode, SessionCloseCode.internalError);
        expect(duplex.closeCode?.reason, 'internal-error');
        expect(client.lifetime, lifetime);
        expect(refreshed, isEmpty);
        expect(failed, isEmpty);
      },
    );

    test(
      'a 401 PROBLEM on the control stream is reported and keeps the session',
      () async {
        final outcome = startRefresh();
        await expectRefreshWritten();
        port.deliverFrame(
          0,
          _payloadFrame(
            FrameType.problem,
            (take) => ProtocolCodec.writeProblem(
              _codec,
              ProblemCodes.unauthenticated,
              take,
            ),
          ),
        );
        final error = await outcome;
        expect(error, isA<AuthenticationRefreshFailed>());
        expect((error! as AuthenticationRefreshFailed).problem?.status, 401);
        expect(failed.single?.title, 'unauthenticated');
        expect(refreshed, isEmpty);
        expect(client.lifetime, lifetime);
        expect(duplex.closeCode, isNull);

        final stream = await duplex.openStream();
        await stream.write(_openBytes());
        expect((await port.next()).streamId, 1);
        port
          ..deliverFrame(1, _frame(FrameType.message, _desk))
          ..deliverFrame(1, SessionFrame.end);
        expect((await _read(stream)).payload, _desk);
      },
    );
  });

  group('OT-SES-922: a RESET is answered at most once, and an answer is never answered', () {
    test('a RESET for a stream that was reset and answered is dropped: it is not answered and the session goes on', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      await stream.reset(StreamResetCode.cancel);
      expect((await port.next()).frame!.type, FrameType.reset);
      // The answer of the peer, and then a RESET for the id that is over.
      port
        ..deliverFrame(1, SessionFrame.reset(StreamResetCode.cancel))
        ..deliverFrame(1, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(port.takeNow(), isNull, reason: 'an answer is never answered');
    });

    test('a RESET for a stream that is over is dropped', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      await stream.write(FrameBytes.encode(SessionFrame.end));
      await port.next();
      port
        ..deliverFrame(1, SessionFrame.end)
        ..deliverFrame(1, SessionFrame.reset(StreamResetCode.cancel));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(port.takeNow(), isNull);
    });

    test('a second RESET of the peer is dropped: the first is answered once, and the code that the stream recorded does not change', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      port.deliverFrame(1, SessionFrame.reset(StreamResetCode.overloaded));
      await _pump();
      final answer = await port.next();
      expect(answer.frame!.type, FrameType.reset);
      port.deliverFrame(1, SessionFrame.reset(StreamResetCode.tooLarge));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(port.takeNow(), isNull, reason: 'no second answer');
      expect(stream.peerReset, StreamResetCode.overloaded);
    });

    test('a RESET for an id that was never opened closes the session protocol-violation', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      // Id 1 is the last the client opened: 2 was never opened.
      port.deliverFrame(2, SessionFrame.reset(StreamResetCode.cancel));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });

    test('a frame that is no RESET for an id that is over still closes the session (OT-SES-910)', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      await stream.reset(StreamResetCode.cancel);
      await port.next();
      port
        ..deliverFrame(1, SessionFrame.reset(StreamResetCode.cancel))
        ..deliverFrame(1, SessionFrame.end);
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
    });
  });

  group('OT-SES-264: the session can lose its connection', () {
    test('loseConnection closes the socket with no status code, reports going-away, ends the streams and writes nothing more', () async {
      await _handshake(port, duplex);
      final stream = await duplex.openStream();
      await stream.write(_openBytes());
      await port.next();
      final pending = stream.read();
      expect(duplex, isA<LostConnection>());
      (duplex as LostConnection).loseConnection();
      expect(duplex.closeCode, SessionCloseCode.goingAway);
      await duplex.whenClosed;
      expect(await pending, isNull);
      await _pump();
      expect(port.closes, [(null, '')], reason: 'a close with no status code');
      expect(port.takeNow(), isNull);
      await expectLater(duplex.openStream(), throwsStateError);
      // A second call, and a close after it, do nothing.
      (duplex as LostConnection).loseConnection();
      await duplex.close(SessionCloseCode.done);
      expect(port.closes, hasLength(1));
      expect(duplex.closeCode, SessionCloseCode.goingAway);
    });

    test('a connection that was closed already is not lost again', () async {
      await _handshake(port, duplex);
      await duplex.close(SessionCloseCode.done);
      (duplex as LostConnection).loseConnection();
      expect(duplex.closeCode, SessionCloseCode.done);
      expect(port.closes, [(1000, 'done')]);
    });
  });
}

final class _FailAfterSchedulesClock implements SessionClock {
  _FailAfterSchedulesClock(this._inner, {required this.allow});

  final ManualClock _inner;
  final int allow;
  int _calls = 0;

  @override
  DateTime get utcNow => _inner.utcNow;

  @override
  SessionTimer schedule(Duration delay, void Function() callback) {
    if (_calls >= allow) {
      throw StateError('clock schedule failed');
    }
    _calls++;
    return _inner.schedule(delay, callback);
  }
}
