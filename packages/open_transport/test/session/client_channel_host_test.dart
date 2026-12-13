@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The queue that the session server keeps for a hub's client channel (OT-SES-611, OT-SES-613) and the scenario
/// `client-channel-too-slow` of `conformance/scenarios/hubs.json`. The calls are `PUSH` of `v1/items/notify`, whose hub
/// is `v1/items` (channel `v1/items/client`); the server has no handler, so the hub is the application's, through
/// `push`, `whenClientChannelReady` and `endClientChannel`.
void main() {
  _handlerTests();
  const push = 'v1/items/notify';

  for (final transport in SessionTransportKind.values) {
    group('the client channel host on ${transport.name}', () {
      late SessionHarness harness;

      Future<DuplexStream> openChannel() async {
        final stream = await harness.openOperation('v1/items/client');
        await harness.writeEnd(stream);
        await pump();
        return stream;
      }

      ClientPushWrite tick(int count) =>
          (codec, take) => ProtocolCodec.writeTick(codec, count, take);

      Uint8List valueOf(int count) {
        Uint8List? bytes;
        final reason = ProtocolCodec.writeTick(
          harness.duplex.client.codec,
          count,
          (b) => bytes = b,
        );
        expect(reason, WireReason.none);
        return bytes!;
      }

      /// The calls of the channel the client reads until [FrameType.problem], `END` or the end of the stream, as
      /// `push:<tick bytes in hex>` and the closing frame as its name.
      Future<List<String>> readChannel(DuplexStream stream) async {
        final read = <String>[];
        while (true) {
          final frame = await harness.readStream(stream);
          if (frame == null) {
            return read;
          }
          if (frame.type == FrameType.push) {
            final value = ProtocolCodec.readPush(
              harness.duplex.client.codec,
              frame.payload,
            );
            expect(value.reason, WireReason.none);
            read.add('${value.value!.operation}:${_hex(value.value!.value)}');
            continue;
          }
          if (frame.type == FrameType.problem) {
            final problem = harness.readProblem(frame);
            read.add('problem:${problem.status}:${problem.title}');
          } else {
            read.add(frame.type.name);
          }
          return read;
        }
      }

      setUp(() {
        harness = SessionHarness.startReady(
          transport: transport,
          withoutHandler: true,
        );
        addTearDown(harness.dispose);
      });

      test('client-channel-push-before-ready, server half: a call before the END is not queued, and only the call after it goes out (OT-SES-613)', () async {
        await harness.handshake();
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.closed,
        );
        final stream = await harness.openOperation('v1/items/client');
        await pump();
        expect(
          await harness.server.push(push, tick(2)),
          ClientPushResult.closed,
          reason:
              'a call sent before the END is read is not a call of the channel',
        );
        await harness.writeEnd(stream);
        await pump();
        expect(
          await harness.server.push(push, tick(3)),
          ClientPushResult.queued,
        );
        harness.server.endClientChannel('v1/items');
        expect(await readChannel(stream), ['$push:${_hex(valueOf(3))}', 'end']);
      });
      test('a call of a channel that takes calls is queued and sent in the order sent (OT-SES-611, 614)', () async {
        await harness.handshake();
        final ready = harness.server.whenClientChannelReady('v1/items');
        final stream = await openChannel();
        expect(await ready, isTrue);
        for (var i = 1; i <= 3; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        harness.server.endClientChannel('v1/items');
        expect(await readChannel(stream), [
          '$push:${_hex(valueOf(1))}',
          '$push:${_hex(valueOf(2))}',
          '$push:${_hex(valueOf(3))}',
          'end',
        ]);
        expect(
          await harness.server.push(push, tick(4)),
          ClientPushResult.closed,
          reason: 'the hub ended the channel',
        );
      });

      test('whenClientChannelReady is true at once for a channel that takes calls, and false when the session drains (OT-SES-613)', () async {
        await harness.handshake();
        await openChannel();
        expect(await harness.server.whenClientChannelReady('v1/items'), isTrue);
        final waiting = harness.server.whenClientChannelReady('v1/alerts');
        unawaited(harness.server.drain());
        expect(await waiting, isFalse);
        expect(
          await harness.server.whenClientChannelReady('v1/items'),
          isFalse,
        );
      });

      test('a hub the catalog does not know is an argument error', () async {
        await harness.handshake();
        expect(
          () => harness.server.whenClientChannelReady('v1/unknown'),
          throwsArgumentError,
        );
      });

      test('a value the writer refuses, and one above the message limit, are refused and never queued (OT-SES-613)', () async {
        await harness.handshake();
        await openChannel();
        expect(
          await harness.server.push(
            push,
            (codec, take) => WireReason.wrongType,
          ),
          ClientPushResult.refused,
        );
        expect(
          await harness.server.push(push, (codec, take) {
            take(Uint8List(SessionLimits.messagePayload));
            return WireReason.none;
          }),
          ClientPushResult.refused,
        );
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.queued,
        );
      });

      test('client-channel-too-slow: at 1,024 queued calls the channel ends with PROBLEM 503 after the queued calls, drops nothing, and opens again (OT-SES-613, 612)', () async {
        await harness.handshake();
        final stream = await openChannel();
        // The client reads nothing. The transport takes the frames its stream credit allows, and a call counts until the
        // transport has taken it, so the 1,024th call that still counts is the one after those.
        const credit = MemoryDuplexPair.streamFrameCapacity;
        const limit = SessionLimits.clientChannelQueueCalls;
        final queued = <int>[];
        for (var i = 1; i <= credit + 1; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
          queued.add(i);
        }
        await pump();
        for (var i = credit + 2; i <= credit + limit; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
            reason: 'call $i',
          );
          queued.add(i);
        }
        expect(queued, hasLength(credit + limit));
        expect(
          await harness.server.push(push, tick(credit + limit + 1)),
          ClientPushResult.closed,
          reason: 'the queue is full: this call is not one of the queued',
        );
        // The client resumes: every queued call arrives in the order sent, then the PROBLEM.
        final read = await readChannel(stream);
        expect(read.last, 'problem:503:client-too-slow');
        expect(read.sublist(0, read.length - 1), [
          for (final i in queued) '$push:${_hex(valueOf(i))}',
        ]);
        // The channel can be opened again at once, and carries the calls sent after it opened: the server freed the key before
        // it wrote the PROBLEM (OT-SES-612).
        final again = await openChannel();
        expect(
          await harness.server.push(push, tick(2)),
          ClientPushResult.queued,
        );
        harness.server.endClientChannel('v1/items');
        expect(await readChannel(again), ['$push:${_hex(valueOf(2))}', 'end']);
      });
      int payloadLength(Uint8List value) {
        Uint8List? payload;
        final reason = ProtocolCodec.writePush(
          harness.duplex.client.codec,
          push,
          value,
          (bytes) => payload = bytes,
        );
        expect(reason, WireReason.none);
        return payload!.length;
      }

      ClientPushWrite value(int size) => (codec, take) {
        take(_stringValue(size));
        return WireReason.none;
      };

      /// Fills the transport (its credit is [MemoryDuplexPair.streamFrameCapacity] frames) and one call more, which the
      /// transport has not taken and which counts: the bytes the queue holds are those of that call. Returns them, and the
      /// number of calls pushed.
      Future<({int counted, int pushed})> fillTransport() async {
        const credit = MemoryDuplexPair.streamFrameCapacity;
        for (var i = 1; i <= credit + 1; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        await pump();
        return (
          counted: payloadLength(valueOf(credit + 1)),
          pushed: credit + 1,
        );
      }

      test('4 MiB of payload: a call that lands on the limit is queued and ends the channel after it, one byte more is closed (OT-SES-613)', () async {
        await harness.handshake();
        final stream = await openChannel();
        final filled = await fillTransport();
        final overhead = payloadLength(_stringValue(100000)) - 100000;
        const first = 1024 * 1024;
        final lastValue =
            SessionLimits.clientChannelQueueBytes -
            filled.counted -
            (first + overhead) -
            overhead;
        expect(
          await harness.server.push(push, value(first)),
          ClientPushResult.queued,
        );
        expect(
          await harness.server.push(push, value(lastValue)),
          ClientPushResult.queued,
          reason: 'the call that lands exactly on the limit',
        );
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.closed,
          reason: 'the channel is ending',
        );
        final read = await readChannel(stream);
        expect(read.last, 'problem:503:client-too-slow');
        expect(
          read.where((entry) => entry.startsWith('$push:')),
          hasLength(filled.pushed + 2),
        );
      });

      test('4 MiB of payload: a call one byte over the limit is closed and ends the channel after the queued calls (OT-SES-613)', () async {
        await harness.handshake();
        final stream = await openChannel();
        final filled = await fillTransport();
        final overhead = payloadLength(_stringValue(100000)) - 100000;
        const first = 1024 * 1024;
        final lastValue =
            SessionLimits.clientChannelQueueBytes -
            filled.counted -
            (first + overhead) -
            overhead;
        expect(
          await harness.server.push(push, value(first)),
          ClientPushResult.queued,
        );
        expect(
          await harness.server.push(push, value(lastValue + 1)),
          ClientPushResult.closed,
        );
        final read = await readChannel(stream);
        expect(read.last, 'problem:503:client-too-slow');
        expect(
          read.where((entry) => entry.startsWith('$push:')),
          hasLength(filled.pushed + 1),
        );
      });

      test('a queue that reached its limit with a peer that takes nothing ends in a reset internal-error after 5 s, and the channel opens again (OT-SES-944, 951)', () async {
        await harness.handshake();
        final stream = await openChannel();
        var closed = false;
        for (var i = 1; i <= SessionLimits.clientChannelQueueCalls + 100; i++) {
          if (await harness.server.push(push, tick(i)) ==
              ClientPushResult.closed) {
            closed = true;
            break;
          }
        }
        expect(closed, isTrue);
        harness.time.advance(const Duration(seconds: 4));
        await pump();
        expect(stream.peerReset, isNull, reason: 'the 5 s have not passed');
        // The deadline runs from the moment the queue reached its limit, whatever the peer does with the frames after it.
        harness.time.advance(const Duration(seconds: 2));
        await pump();
        expect(stream.peerReset, StreamResetCode.internalError);
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.closed,
          reason: 'the channel is gone',
        );
        final again = await openChannel();
        expect(
          await harness.server.push(push, tick(2)),
          ClientPushResult.queued,
        );
        harness.server.endClientChannel('v1/items');
        expect(await readChannel(again), ['$push:${_hex(valueOf(2))}', 'end']);
      });

      test('the END of a hub that ended is bounded the same way: 5 s after endClientChannel the stream is reset internal-error (OT-SES-944)', () async {
        await harness.handshake();
        final stream = await openChannel();
        // More calls than the transport takes without a reader, so the END has to wait behind them.
        for (var i = 1; i <= MemoryDuplexPair.streamFrameCapacity + 10; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        harness.server.endClientChannel('v1/items');
        harness.time.advance(const Duration(seconds: 6));
        await pump();
        expect(stream.peerReset, StreamResetCode.internalError);
      });

      test('whenClientChannelReady waits for the next channel while one is ending, and completes with it (OT-SES-613, 612)', () async {
        await harness.handshake();
        final stream = await openChannel();
        for (var i = 1; i <= SessionLimits.clientChannelQueueCalls + 100; i++) {
          if (await harness.server.push(push, tick(i)) ==
              ClientPushResult.closed) {
            break;
          }
        }
        var ready = false;
        final next = harness.server.whenClientChannelReady('v1/items').then((
          value,
        ) {
          ready = true;
          return value;
        });
        await pump();
        expect(
          ready,
          isFalse,
          reason: 'the channel is ending: wait for the next one',
        );
        // The client reads to the PROBLEM and opens the channel again: the wait is for that channel.
        await readChannel(stream);
        await pump();
        expect(ready, isFalse, reason: 'the old channel ending ends no wait');
        await openChannel();
        expect(await next.timeout(const Duration(seconds: 2)), isTrue);
      });

      test('a wait for a hub is false after the peer closed the session, and the queue is gone (OT-SES-613)', () async {
        await harness.handshake();
        await openChannel();
        final waiting = harness.server.whenClientChannelReady('v1/alerts');
        await harness.duplex.client.close(SessionCloseCode.done);
        expect(await waiting.timeout(const Duration(seconds: 2)), isFalse);
        await pump();
        expect(
          harness.server.liveStreamCount,
          0,
          reason: 'the channel call ended with the session',
        );
      });

      test('a client that resets the channel stops it: later calls are closed and the channel opens again (OT-SES-612)', () async {
        await harness.handshake();
        final stream = await openChannel();
        await stream.reset(StreamResetCode.cancel);
        await pump();
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.closed,
        );
        final again = await openChannel();
        expect(
          await harness.server.push(push, tick(2)),
          ClientPushResult.queued,
        );
        harness.server.endClientChannel('v1/items');
        expect(await readChannel(again), ['$push:${_hex(valueOf(2))}', 'end']);
      });
    });
  }
}

/// The host with an `OperationHandler` on the channel: the queue and the handler share the call.
void _handlerTests() {
  const push = 'v1/items/notify';
  for (final transport in SessionTransportKind.values) {
    group('the client channel host with a handler on ${transport.name}', () {
      late SessionHarness harness;
      late _Hub hub;

      ClientPushWrite tick(int count) =>
          (codec, take) => ProtocolCodec.writeTick(codec, count, take);

      setUp(() {
        hub = _Hub();
        harness = SessionHarness.startReady(
          transport: transport,
          handler: hub,
          onHostFault: (_, _) {},
        );
        addTearDown(harness.dispose);
        addTearDown(() {
          if (!hub.finish.isCompleted) {
            hub.finish.complete();
          }
        });
      });

      Future<DuplexStream> openChannel() async {
        final stream = await harness.openOperation('v1/items/client');
        await harness.writeEnd(stream);
        await hub.entered.future.timeout(const Duration(seconds: 2));
        return stream;
      }

      test('a handler that returns ends the channel: the queued calls, then END (OT-SES-613)', () async {
        await harness.handshake();
        final stream = await openChannel();
        for (var i = 1; i <= 3; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        hub.finish.complete();
        final types = <FrameType>[];
        while (true) {
          final frame = await harness.readStream(stream);
          if (frame == null) {
            break;
          }
          types.add(frame.type);
          if (frame.type == FrameType.end) {
            break;
          }
        }
        expect(types, [
          FrameType.push,
          FrameType.push,
          FrameType.push,
          FrameType.end,
        ]);
      });

      test('a handler that throws while the peer reads nothing frees the slot inside the deadline (OT-SES-944, 410)', () async {
        await harness.handshake();
        final stream = await openChannel();
        // More calls than the transport takes: the writer of the queue waits for the peer.
        for (var i = 1; i <= MemoryDuplexPair.streamFrameCapacity + 10; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        expect(harness.server.liveStreamCount, 1);
        hub.fail = true;
        hub.finish.complete();
        await pump();
        await pump();
        expect(harness.server.liveStreamCount, 0, reason: 'the slot is free');
        // What the transport took, then the PROBLEM 500 of OT-SES-410.
        var pushes = 0;
        late Problem problem;
        while (true) {
          final frame = await harness.readStream(stream);
          expect(frame, isNotNull);
          if (frame!.type == FrameType.push) {
            pushes++;
            continue;
          }
          expect(frame.type, FrameType.problem);
          problem = harness.readProblem(frame);
          break;
        }
        expect(pushes, greaterThan(0));
        expect(problem.status, 500);
        // The client opens the channel again at once: the key was freed, so this is no 409 `client-already-open`.
        final again = await harness.openOperation('v1/items/client');
        await harness.writeEnd(again);
        final next = await harness.readStream(again);
        expect(next?.type, FrameType.problem);
        expect(harness.readProblem(next!).title, isNot('client-already-open'));
      });

      test('a handler that returns while the peer reads nothing is bounded by the deadline: reset internal-error after 5 s, the slot freed, the reopen not 409 (OT-SES-944, 612)', () async {
        await harness.handshake();
        final stream = await openChannel();
        for (var i = 1; i <= MemoryDuplexPair.streamFrameCapacity + 10; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        hub.finish.complete();
        await pump();
        harness.time.advance(const Duration(seconds: 4));
        await pump();
        expect(stream.peerReset, isNull, reason: 'the 5 s have not passed');
        harness.time.advance(const Duration(seconds: 2));
        await pump();
        await pump();
        expect(stream.peerReset, StreamResetCode.internalError);
        expect(harness.server.liveStreamCount, 0);
        final again = await harness.openOperation('v1/items/client');
        await harness.writeEnd(again);
        await pump();
        expect(
          again.peerReset,
          isNull,
          reason: 'the channel was free: nothing refused the reopen',
        );
      });

      test('a re-judge that cancels a channel whose handler throws on cancellation still ends it with the 403, not a 500 (OT-SES-259, 410)', () async {
        await harness.handshake(token: 'member-promoted');
        hub.fail = true;
        final stream = await harness.openOperation('v1/alerts/client');
        await harness.writeEnd(stream);
        await hub.entered.future.timeout(const Duration(seconds: 2));
        harness.time.advance(const Duration(seconds: 150));
        await harness.writeRefresh('member-demoted');
        expect((await harness.readControl())?.type, FrameType.refreshed);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.problem);
        expect(harness.readProblem(frame!).status, 403);
      });

      test('endClientChannel before the END is read is not lost: the channel ends with END once it is read (OT-SES-613)', () async {
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/client');
        await pump();
        harness.server.endClientChannel('v1/items');
        final ready = harness.server.whenClientChannelReady('v1/items');
        await harness.writeEnd(stream);
        await hub.entered.future.timeout(const Duration(seconds: 2));
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.end);
        // The wait was for a channel that takes calls, and the hub had ended this one: it ends with `false`.
        expect(await ready.timeout(const Duration(seconds: 2)), isFalse);
      });
    });
  }
}

/// A handler for the channel that returns when [finish] completes, or throws when [fail] is set.
final class _Hub implements OperationHandler {
  final Completer<void> entered = Completer<void>();
  final Completer<void> finish = Completer<void>();
  bool fail = false;

  @override
  Future<void> handle(OperationCall operation) async {
    if (!entered.isCompleted) {
      entered.complete();
    }
    await Future.any([finish.future, operation.cancellation]);
    if (fail) {
      throw StateError('the hub failed');
    }
  }
}

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

/// A MessagePack value of exactly [size] bytes (a `str 32` of [size] - 5 letters), so a reader of the channel finds a
/// whole value in it.
Uint8List _stringValue(int size) {
  final bytes = Uint8List(size)..fillRange(5, size, 0x61);
  bytes[0] = 0xdb;
  ByteData.sublistView(bytes).setUint32(1, size - 5);
  return bytes;
}
