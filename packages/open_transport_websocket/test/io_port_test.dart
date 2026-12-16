@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:open_transport_websocket/src/io_port.dart';
import 'package:test/test.dart';

import 'support/memory_port.dart';

Future<void> _pump() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A [ByteChannel] in memory. While [stall] holds, no flush completes: the peer stopped reading.
final class FakeChannel implements ByteChannel {
  FakeChannel({this.closeInputOnDestroy = true, bool sync = false}) {
    _input = StreamController<Uint8List>(
      sync: sync,
      onCancel: () => inputCancelled = true,
    );
  }

  /// Whether [destroy] closes [input] (false simulates a channel whose input stream stays open).
  final bool closeInputOnDestroy;

  late final StreamController<Uint8List> _input;

  /// Whether the listener on [input] cancelled its subscription.
  bool inputCancelled = false;

  /// How many times [destroy] was invoked.
  int destroyCount = 0;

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

  /// Completes when the port ended the connection at once.
  final Completer<void> destroyed = Completer<void>();

  @override
  void destroy() {
    destroyCount++;
    if (!destroyed.isCompleted) {
      destroyed.complete();
    }
    if (closeInputOnDestroy && !_input.isClosed) {
      unawaited(_input.close());
    }
  }

  /// Delivers [bytes] from the server as one chunk.
  void receive(List<int> bytes) => _input.add(Uint8List.fromList(bytes));
}

final class _ThrowingClock implements SessionClock {
  _ThrowingClock(this._error);

  final Error _error;

  @override
  DateTime get utcNow => DateTime.utc(2026, 12, 18);

  @override
  SessionTimer schedule(Duration delay, void Function() callback) =>
      throw _error;
}

final class _CountingClock implements SessionClock {
  _CountingClock(this._inner);

  final ManualClock _inner;
  int schedules = 0;

  @override
  DateTime get utcNow => _inner.utcNow;

  @override
  SessionTimer schedule(Duration delay, void Function() callback) {
    schedules++;
    return _inner.schedule(delay, callback);
  }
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

/// Runs [body] and returns every error that reached its zone uncaught; any error thrown by [body] itself is rethrown.
Future<List<Object>> _uncaught(Future<void> Function() body) async {
  final errors = <Object>[];
  final done = Completer<void>();
  runZonedGuarded(() async {
    try {
      await body();
      done.complete();
    } on Object catch (error, stackTrace) {
      done.completeError(error, stackTrace);
    }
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

  test('ws-close-answered-while-a-frame-write-is-held (OT-SES-942, OT-SES-241): the transport takes no byte, the server closes overloaded, and the client does not wait for its write: it ends the connection at 2 s on the session clock and reports the call failed with the close it read', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel();
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      // The frame of the call is in flight: the transport takes nothing.
      channel.stall = Completer<void>();
      var written = false;
      final write = stream
          .write(FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))))
          .then<void>((_) => written = true);
      await _pump();
      expect(channel.added, hasLength(1));
      final read = stream.read();
      channel.receive(_close(4007, 'overloaded'));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(await read, isNull, reason: 'the call is reported failed');
      await expectLater(duplex.openStream(), throwsStateError);
      expect(
        written,
        isFalse,
        reason: 'the held write is still held: nothing waited for it',
      );
      // The answer to the close waits behind the held write; the port gives up at exactly 2 s on the session clock.
      clock.advance(const Duration(milliseconds: 1999));
      await _pump();
      expect(
        channel.destroyed.isCompleted,
        isFalse,
        reason: 'the 2 s close bound has not elapsed at 1,999 ms',
      );
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      expect(
        channel.added,
        hasLength(1),
        reason: 'the answer to the close never reached the transport',
      );
      channel.stall!.complete();
      channel.stall = null;
      await write;
      await _pump();
      expect(
        channel.added,
        hasLength(1),
        reason: 'the queued close answer is never written after destroy',
      );
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: unstarted queued frame and pong behind a stalled write are abandoned on peer close', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel();
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      channel.stall = Completer<void>();
      final first = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      final second = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(1))),
      );
      final secondFailed = expectLater(second, throwsStateError);
      channel.receive(_server(0x9, [0x01]));
      await _pump();
      expect(channel.added, hasLength(1));
      channel.receive(_close(4007, 'overloaded'));
      await duplex.whenClosed;
      channel.stall!.complete();
      channel.stall = null;
      await first;
      await secondFailed;
      await channel.destroyed.future;
      await _pump();
      expect(channel.added, hasLength(2));
      expect(channel.added[0][0], 0x82);
      expect(channel.added[1][0], 0x88);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: unstarted queued frame and pong behind a stalled write are abandoned on local close', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel();
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      channel.stall = Completer<void>();
      final first = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      final second = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(1))),
      );
      final secondFailed = expectLater(second, throwsStateError);
      channel.receive(_server(0x9, [0x01]));
      await _pump();
      expect(channel.added, hasLength(1));
      var closeDone = false;
      final closing = duplex
          .close(SessionCloseCode.done)
          .then<void>((_) => closeDone = true);
      await _pump();
      channel.stall!.complete();
      channel.stall = null;
      await first;
      await secondFailed;
      await _pump();
      // The close frame went out; now wait for the peer's close answer up to 2 s.
      clock.advance(const Duration(milliseconds: 1999));
      await _pump();
      expect(closeDone, isFalse);
      clock.advance(const Duration(milliseconds: 1));
      await closing;
      expect(closeDone, isTrue);
      expect(channel.added, hasLength(2));
      expect(channel.added[0][0], 0x82);
      expect(channel.added[1][0], 0x88);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: local close while write is stalled on a non-closing channel waits once (2 s), cancels input subscription, and ignores late errors', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final events = port.events.listen((_) {});
      channel.stall = Completer<void>();
      final send1 = port.send(Uint8List.fromList([0x01]));
      final send1Failed = expectLater(
        send1,
        throwsA(isA<WebSocketSendFailed>()),
      );
      await _pump();
      var closeDone = false;
      final closing = port
          .close(1000, 'done')
          .then<void>((_) => closeDone = true);
      await _pump();
      clock.advance(const Duration(milliseconds: 1999));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      expect(closeDone, isFalse);
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      await closing;
      expect(channel.destroyed.isCompleted, isTrue);
      expect(closeDone, isTrue, reason: 'no second 2 s timer is armed');
      expect(channel.inputCancelled, isTrue);
      channel.stall!.completeError(const SocketException('closed'));
      channel.stall = null;
      await send1Failed;
      await _pump();
      expect(channel.added, hasLength(1));
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: peer close while write is stalled on a non-closing channel cancels input subscription and ignores late StateError', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final events = port.events.listen((_) {});
      channel.stall = Completer<void>();
      final send1 = port.send(Uint8List.fromList([0x01]));
      final send1Failed = expectLater(
        send1,
        throwsA(isA<WebSocketSendFailed>()),
      );
      await _pump();
      channel.receive(_close(4007, 'overloaded'));
      await _pump();
      clock.advance(const Duration(milliseconds: 1999));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      expect(channel.inputCancelled, isTrue);
      channel.stall!.completeError(StateError('closed'));
      channel.stall = null;
      await send1Failed;
      await _pump();
      expect(channel.added, hasLength(1));
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  for (final (label, Object failure) in [
    ('SocketException', const SocketException('closed')),
    ('StateError', StateError('closed')),
  ]) {
    test(
      'OT-SES-942: close flush failing with $label at 1,500 ms on a non-closing channel finishes immediately with no peer-answer wait',
      () async {
        final errors = await _uncaught(() async {
          final clock = ManualClock(DateTime.utc(2026, 12, 18));
          final channel = FakeChannel(closeInputOnDestroy: false);
          final port = IoWebSocketPort(channel, Random(1), clock: clock);
          final events = port.events.listen((_) {});
          channel.stall = Completer<void>();
          var closeDone = false;
          final closing = port
              .close(1000, 'done')
              .then<void>((_) => closeDone = true);
          await _pump();
          clock.advance(const Duration(milliseconds: 1500));
          await _pump();
          expect(closeDone, isFalse);
          channel.stall!.completeError(failure);
          channel.stall = null;
          await _pump();
          expect(closeDone, isTrue, reason: 'no further clock advance needed');
          await closing;
          expect(channel.destroyed.isCompleted, isTrue);
          expect(channel.inputCancelled, isTrue);
          await events.cancel();
        });
        expect(errors, isEmpty);
      },
    );
  }

  test('OT-SES-942: pong timeout on a non-closing channel rejects subsequent send immediately and finishes close with no second wait', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final events = port.events.listen((_) {});
      channel
        ..stall = Completer<void>()
        ..receive(_server(0x9, [0x01]));
      await _pump();
      expect(channel.added, hasLength(1));
      clock.advance(const Duration(milliseconds: 2000));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      Object? sendError;
      unawaited(
        port
            .send(Uint8List.fromList([0x01]))
            .then<void>((_) {}, onError: (Object e) => sendError = e),
      );
      await _pump();
      expect(sendError, isA<WebSocketSendFailed>());
      expect(channel.added, hasLength(1));
      var closeDone = false;
      final closing = port
          .close(1000, 'done')
          .then<void>((_) => closeDone = true);
      await _pump();
      expect(
        closeDone,
        isTrue,
        reason: 'no second 2 s wait after pong timeout',
      );
      await closing;
      expect(channel.inputCancelled, isTrue);
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
      expect(channel.added, hasLength(1));
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: direct close stalled flush times out at 2,000 ms and absorbs late SocketException', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final events = port.events.listen((_) {});
      channel.stall = Completer<void>();
      var closeDone = false;
      final closing = port
          .close(1000, 'done')
          .then<void>((_) => closeDone = true);
      await _pump();
      expect(channel.added, hasLength(1));
      clock.advance(const Duration(milliseconds: 1999));
      await _pump();
      expect(closeDone, isFalse);
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      expect(closeDone, isTrue);
      await closing;
      expect(channel.destroyed.isCompleted, isTrue);
      expect(channel.inputCancelled, isTrue);
      channel.stall!.completeError(const SocketException('late'));
      channel.stall = null;
      await _pump();
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: synchronously re-entrant ByteChannel.destroy invoking onDone does not recurse and calls destroy once', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(sync: true);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final events = port.events.listen((_) {});
      final closing = port.close(1000, 'done');
      await _pump();
      clock.advance(const Duration(seconds: 2));
      await closing;
      await _pump();
      expect(channel.destroyCount, 1);
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: peer close arriving after a pong timeout emits the peer close code without replacing it with an empty close', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final closed = <(int?, String)>[];
      final events = port.events.listen((event) {
        if (event is WebSocketClosed) {
          closed.add((event.code, event.reason));
        }
      });
      channel
        ..stall = Completer<void>()
        ..receive(_server(0x9, [0x01]));
      await _pump();
      expect(channel.added, hasLength(1));
      clock.advance(const Duration(milliseconds: 2000));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      channel.receive(_close(4007, 'overloaded'));
      await _pump();
      expect(closed, [(4007, 'overloaded')]);
      expect(channel.added, hasLength(1));
      expect(channel.added.single[0], 0x8A);
      expect(channel.inputCancelled, isTrue);
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
      expect(channel.added, hasLength(1));
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942: pong timeout stops pumping queued pongs and ignores subsequent pings', () async {
    final errors = await _uncaught(() async {
      final manual = ManualClock(DateTime.utc(2026, 12, 18));
      final clock = _CountingClock(manual);
      final channel = FakeChannel(closeInputOnDestroy: false);
      final port = IoWebSocketPort(channel, Random(1), clock: clock);
      final events = port.events.listen((_) {});
      channel
        ..stall = Completer<void>()
        ..receive(_server(0x9, [0x01]));
      await _pump();
      expect(channel.added, hasLength(1));
      expect(clock.schedules, 1);
      channel.receive(_server(0x9, [0x02]));
      await _pump();
      manual.advance(const Duration(milliseconds: 2000));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      expect(clock.schedules, 1);
      expect(channel.added, hasLength(1));
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
      expect(clock.schedules, 1);
      expect(channel.added, hasLength(1));
      channel.receive(_server(0x9, [0x03]));
      await _pump();
      expect(clock.schedules, 1);
      expect(channel.added, hasLength(1));
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  for (final (label, Error error) in [
    ('UnsupportedError', UnsupportedError('clock unavailable')),
    ('StateError', StateError('clock disposed')),
  ]) {
    test(
      'OT-SES-942: SessionClock.schedule throwing $label synchronously on close still destroys, cancels input, and skips writing',
      () async {
        final errors = await _uncaught(() async {
          final channel = FakeChannel(closeInputOnDestroy: false);
          final port = IoWebSocketPort(
            channel,
            Random(1),
            clock: _ThrowingClock(error),
          );
          final events = port.events.listen((_) {});
          channel.stall = Completer<void>();
          await expectLater(port.close(1000, 'done'), throwsA(same(error)));
          await _pump();
          expect(channel.destroyed.isCompleted, isTrue);
          expect(channel.inputCancelled, isTrue);
          expect(channel.added, isEmpty);
          await events.cancel();
        });
        expect(errors, isEmpty);
      },
    );

    test(
      'OT-SES-942: SessionClock.schedule throwing $label synchronously on inbound ping tears down with no uncaught error',
      () async {
        final errors = await _uncaught(() async {
          final channel = FakeChannel(closeInputOnDestroy: false);
          final port = IoWebSocketPort(
            channel,
            Random(1),
            clock: _ThrowingClock(error),
          );
          var eventsClosed = false;
          final events = port.events.listen(
            (_) {},
            onDone: () => eventsClosed = true,
          );
          channel.receive(_server(0x9, [0x01]));
          await _pump();
          expect(channel.destroyed.isCompleted, isTrue);
          expect(channel.inputCancelled, isTrue);
          expect(channel.added, isEmpty);
          expect(eventsClosed, isTrue);
          await events.cancel();
        });
        expect(errors, isEmpty);
      },
    );

    test(
      'OT-SES-942: SessionClock.schedule throwing $label synchronously on inbound peer close preserves the close code with no uncaught error',
      () async {
        final errors = await _uncaught(() async {
          final channel = FakeChannel(closeInputOnDestroy: false);
          final port = IoWebSocketPort(
            channel,
            Random(1),
            clock: _ThrowingClock(error),
          );
          final closed = <(int?, String)>[];
          var eventsClosed = false;
          final events = port.events.listen((event) {
            if (event is WebSocketClosed) {
              closed.add((event.code, event.reason));
            }
          }, onDone: () => eventsClosed = true);
          channel.receive(_close(4007, 'overloaded'));
          await _pump();
          expect(closed, [(4007, 'overloaded')]);
          expect(eventsClosed, isTrue);
          expect(channel.destroyed.isCompleted, isTrue);
          expect(channel.inputCancelled, isTrue);
          expect(channel.added, isEmpty);
          await events.cancel();
        });
        expect(errors, isEmpty);
      },
    );
  }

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
