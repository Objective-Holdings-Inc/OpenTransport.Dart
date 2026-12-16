// OT-SES-353: a server charges every `MESSAGE` that a client sends, and the payload of every `OPEN`, to the per-session byte budget
// from the bytes, by the walk of OT-SES-354, before the value is decoded and judged. The scenarios of `operations.json` and
// `limits.json` on a server built with a budget of 4,096 bytes, on both session transports.
//
// A Dart handler reads the frames of its call itself and decodes them: the session layer judges no value of a `MESSAGE`. So
// "the handler is never called" of the scenarios is, here, a handler that is given no message: it was started by the `OPEN`,
// reads, and the read ends with the close. What the wire shows is the same: the close `overloaded` and no `PROBLEM`.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The payload of a record of `members`: a MessagePack array of one item per member.
Uint8List _record(List<List<int>> members) => Uint8List.fromList([
  0x90 + members.length,
  for (final member in members) ...member,
]);

/// An array of [count] ones, with a 16-bit count as the scenarios write it.
List<int> _ones(int count) => [
  0xdc,
  count >> 8,
  count & 0xff,
  ...List.filled(count, 1),
];

/// `{count: [1, ...]}`, the message of a client stream.
Uint8List _upload(int ones) => _record([_ones(ones)]);

/// `{id: [1, ...], text: "x"}`, a request that carries an array where a uuid is expected.
Uint8List _item(int ones) => _record([
  _ones(ones),
  [0xa1, 0x78],
]);

Uint8List _frame(FrameType type, Uint8List payload) =>
    FrameBytes.encode(SessionFrame(type, payload));

/// A handler that reads its call and keeps the messages it was given; when [refuse], it judges the first one refused.
final class _ReadingHandler implements OperationHandler {
  _ReadingHandler({this.refuse = false});

  final bool refuse;
  final List<Uint8List> messages = [];

  @override
  Future<void> handle(OperationCall call) async {
    while (true) {
      final raw = await call.stream.read();
      if (raw == null) {
        return;
      }
      final frame = FrameCodec.tryRead(
        raw,
        call.transport,
        SessionLimits.messagePayload,
      ).frame;
      if (frame == null || frame.type == FrameType.end) {
        return;
      }
      if (frame.type != FrameType.message) {
        continue;
      }
      messages.add(frame.payload);
      if (refuse) {
        // The value is judged when the frame has been read (OT-SES-341): refused, answered at once.
        await call.writeProblem(
          ProblemCodes.create(400, 'invalid-data', detail: 'wrong-type'),
        );
        return;
      }
    }
  }
}

/// A handler that follows the contract of `SessionFrames.read`: a clean end of the client's direction without `END` is a
/// `missing-end` that it answers with a `PROBLEM`; a refused frame ends the call. It keeps what it was given and what it wrote.
final class _AnswersMissingEnd implements OperationHandler {
  final List<Uint8List> messages = [];
  bool answeredMissingEnd = false;
  bool sawRefusal = false;

  @override
  Future<void> handle(OperationCall call) async {
    while (true) {
      final read = await SessionFrames.read(call.stream, call.transport);
      if (read.refused) {
        sawRefusal = true;
        return;
      }
      final frame = read.frame;
      if (frame == null) {
        answeredMissingEnd = true;
        await call.writeProblem(
          ProblemCodes.create(400, 'invalid-data', detail: 'missing-end'),
        );
        return;
      }
      if (frame.type == FrameType.end) {
        return;
      }
      if (frame.type == FrameType.message) {
        messages.add(frame.payload);
      }
    }
  }
}

/// A handler that keeps reading after a refusal: it takes two frames and keeps what it was given.
final class _KeepsReading implements OperationHandler {
  final List<Uint8List?> reads = [];
  final Completer<void> done = Completer<void>();

  @override
  Future<void> handle(OperationCall call) async {
    reads
      ..add(await call.stream.read())
      ..add(await call.stream.read());
    done.complete();
  }
}

void main() {
  for (final transport in SessionTransportKind.values) {
    group('OT-SES-353 on ${transport.name}', () {
      late _ReadingHandler handler;

      Future<SessionHarness> serve({bool refuse = false, int? budget}) async {
        handler = _ReadingHandler(refuse: refuse);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
          sessionBufferBytes: budget ?? 4096,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        return harness;
      }

      /// The call is open, its message is written, and the session closes `overloaded` with no `PROBLEM`.
      Future<void> expectOverloaded(
        SessionHarness harness,
        DuplexStream stream,
        Uint8List message,
      ) async {
        await stream.write(_frame(FrameType.message, message));
        await harness.waitClosed(SessionCloseCode.overloaded);
        await _expectNothingQueued(stream, 'a message that does not fit');
        expect(
          handler.messages,
          isEmpty,
          reason: 'the handler is given nothing',
        );
      }

      test('client-stream-refused-message-over-the-budget-closes-overloaded: 65 + 63 x 64 = 4,097 bytes close the session, whether or not the value would be refused', () async {
        final harness = await serve();
        final stream = await harness.openOperation('v1/items/upload');
        await expectOverloaded(harness, stream, _upload(61));
      });

      test('client-stream-refused-message-within-the-budget-is-answered: 64 + 62 x 64 = 4,032 bytes fit, the refused value is answered PROBLEM 400 at once, and its charge is released', () async {
        final harness = await serve(refuse: true);
        final first = await harness.openOperation('v1/items/upload');
        await first.write(_frame(FrameType.message, _upload(60)));
        final problem = await harness.readStream(first);
        expect(problem?.type, FrameType.problem);
        expect(harness.readProblem(problem!).status, 400);
        expect(harness.readProblem(problem).detail, 'wrong-type');
        expect(harness.server.closeCode, isNull);
        // The charge of 4,032 bytes was released: the same message on a second stream fits again, which it cannot if the first
        // were still held (4,032 + 4,032 is over 4,096).
        final second = await harness.openOperation('v1/items/upload');
        await second.write(_frame(FrameType.message, _upload(60)));
        expect((await harness.readStream(second))?.type, FrameType.problem);
        expect(harness.server.closeCode, isNull);
        expect(handler.messages, hasLength(2));
      });

      test('unary-request-over-the-budget-closes-overloaded: 66 + 63 x 64 = 4,098 bytes close the session, no PROBLEM', () async {
        final harness = await serve();
        final stream = await harness.openOperation('v1/items');
        await expectOverloaded(harness, stream, _item(60));
      });

      test('unary-request-within-the-budget-is-answered: 65 + 62 x 64 = 4,033 bytes fit and the refused value is answered PROBLEM 400', () async {
        final harness = await serve(refuse: true);
        final stream = await harness.openOperation('v1/items');
        await stream.write(_frame(FrameType.message, _item(59)));
        await harness.writeEnd(stream);
        final problem = await harness.readStream(stream);
        expect(problem?.type, FrameType.problem);
        expect(harness.readProblem(problem!).detail, 'wrong-type');
        expect(harness.server.closeCode, isNull);
      });

      test('duplex-message-over-the-budget-closes-overloaded: the message of a duplex that the handler is given at once is charged first', () async {
        final harness = await serve();
        final stream = await harness.openOperation('v1/items/chat/{id}', [
          OpenParameter('id', UuidSlotValue(itemId)),
        ]);
        await expectOverloaded(harness, stream, _item(60));
      });

      test('message-deeper-than-64-levels-is-charged-first: 65 nested arrays and a nil are 66 values, 66 + 66 x 64 = 4,290 bytes, and close the session before the depth is judged', () async {
        final harness = await serve();
        final stream = await harness.openOperation('v1/items/upload');
        final message = Uint8List.fromList([...List.filled(65, 0x91), 0xc0]);
        await expectOverloaded(harness, stream, message);
      });

      test('a message that does not fit is a refusal of the stream, not a clean end: a handler that follows the contract of SessionFrames.read answers no missing-end, writes no PROBLEM and no host fault is reported', () async {
        final handler = _AnswersMissingEnd();
        final faults = <Object>[];
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
          sessionBufferBytes: 4096,
          onHostFault: (error, _) => faults.add(error),
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/upload');
        await stream.write(_frame(FrameType.message, _upload(61)));
        await harness.waitClosed(SessionCloseCode.overloaded);
        await _expectNothingQueued(stream, 'a message that does not fit');
        expect(handler.sawRefusal, isTrue);
        expect(handler.answeredMissingEnd, isFalse);
        expect(handler.messages, isEmpty);
        expect(faults, isEmpty);
      });

      test('the refusal sticks: a message that fits and is queued behind the one that did not is not handed over either', () async {
        final handler = _KeepsReading();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
          sessionBufferBytes: 4096,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/upload');
        // Both are written before the handler reads: the second would fit if it were read first.
        await stream.write(_frame(FrameType.message, _upload(61)));
        await stream.write(_frame(FrameType.message, _upload(1)));
        await handler.done.future.timeout(const Duration(seconds: 2));
        expect(handler.reads, [isNull, isNull]);
        await harness.waitClosed(SessionCloseCode.overloaded);
      });

      test('open-parameters-over-the-budget-close-overloaded: an OPEN of 83 bytes and 64 values is 4,179 bytes, and closes the session before its parameters are decoded', () async {
        final harness = await serve();
        final stream = await harness.duplex.client.openStream();
        final key = 'v1/items/get/{id}'.codeUnits;
        final payload = Uint8List.fromList([
          0x92,
          0xa0 + key.length,
          ...key,
          0x91,
          ..._ones(60),
        ]);
        expect(payload, hasLength(83));
        await stream.write(_frame(FrameType.open, payload));
        await harness.waitClosed(SessionCloseCode.overloaded);
        await _expectNothingQueued(stream, 'an OPEN that does not fit');
        expect(handler.messages, isEmpty);
      });

      test('an OPEN that fits is charged and released: a hundred calls never exhaust the budget', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          sessionBufferBytes: 4096,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        for (var i = 0; i < 100; i++) {
          final stream = await harness.openGet();
          expect((await harness.readStream(stream))?.type, FrameType.message);
          expect((await harness.readStream(stream))?.type, FrameType.end);
        }
        expect(harness.server.closeCode, isNull);
      });
    });
  }

  test('the walk of JSON charges a MESSAGE too: 62 numbers of an array are 63 values, 125 + 63 x 64 = 4,157 bytes, over a budget of 4,096', () async {
    final handler = _ReadingHandler();
    final harness = SessionHarness.startReady(
      handler: handler,
      codec: SessionCodecKind.json,
      sessionBufferBytes: 4096,
    );
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/items/upload');
    final text = '[${List.filled(62, '1').join(',')}]';
    await stream.write(
      _frame(FrameType.message, Uint8List.fromList(text.codeUnits)),
    );
    await harness.waitClosed(SessionCloseCode.overloaded);
    await _expectNothingQueued(stream, 'a JSON message that does not fit');
    expect(handler.messages, isEmpty);
  });

  test('message-of-millions-of-values-closes-overloaded: 4 MiB of one-byte items close a session of the default budget, before the array is decoded', () async {
    final handler = _ReadingHandler();
    final harness = SessionHarness.startReady(handler: handler);
    addTearDown(harness.dispose);
    await harness.handshake();
    final stream = await harness.openOperation('v1/items');
    final payload = Uint8List(SessionLimits.messagePayload)
      ..setRange(0, 5, const [0xdd, 0x00, 0x3f, 0xff, 0xfb])
      ..fillRange(5, SessionLimits.messagePayload, 0x01);
    await stream.write(_frame(FrameType.message, payload));
    await harness.waitClosed(SessionCloseCode.overloaded);
    await _expectNothingQueued(stream, 'a message of millions of values');
    expect(handler.messages, isEmpty);
  });
}

/// The stream holds no frame: nothing the server wrote is waiting to be read (a `PROBLEM` for a message that did not fit would be).
Future<void> _expectNothingQueued(DuplexStream stream, String what) async {
  await pump();
  stream.cancelRead();
  expect(await stream.read(), isNull, reason: 'no PROBLEM for $what');
}
