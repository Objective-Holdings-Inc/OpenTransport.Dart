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
import 'package:open_transport_websocket/src/websocket_close.dart';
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

  /// Ends [input] (simulates a peer TCP FIN).
  void closeInput() {
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
  }
}

/// A [WriteTrackablePort] whose `send()` settles without firing [onWriteTaken],
/// isolating `_WebSocketDuplex._send`'s `isClosingOrClosed` guard when a peer close is
/// already queued on [events].
final class _QueuedClosePort implements WriteTrackablePort {
  final StreamController<WebSocketEvent> _events =
      StreamController<WebSocketEvent>();
  final Completer<void> stall = Completer<void>();
  bool _hasWriteInFlight = false;
  bool _closingOrClosed = false;
  final List<(int?, String)> closes = [];

  @override
  bool get observesControlFrames => true;

  @override
  bool get hasWriteInFlight => _hasWriteInFlight;

  @override
  bool get isClosingOrClosed => _closingOrClosed;

  @override
  bool get hasIncompleteMessage => false;

  @override
  set onWriteTaken(void Function()? callback) {}

  @override
  set onIncompleteMessage(void Function(bool started)? callback) {}

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  Future<void> send(Uint8List message) async {
    _hasWriteInFlight = true;
    await stall.future;
    _hasWriteInFlight = false;
  }

  void queuePeerClose(int? code, String reason) {
    _closingOrClosed = true;
    _events.add(WebSocketClosed(code, reason));
    unawaited(_events.close());
  }

  @override
  Future<void> close(int? code, String reason) async {
    _closingOrClosed = true;
    closes.add((code, reason));
  }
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
  _CountingClock(this._inner, {this.failOnCall});

  final ManualClock _inner;
  final int? failOnCall;
  int schedules = 0;

  @override
  DateTime get utcNow => _inner.utcNow;

  @override
  SessionTimer schedule(Duration delay, void Function() callback) {
    schedules++;
    if (failOnCall != null && schedules == failOnCall) {
      throw StateError('clock schedule failed');
    }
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
      await expectLater(write, throwsStateError);
      expect(
        written,
        isFalse,
        reason:
            'a write whose flush resolves after destroy is never reported sent',
      );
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

  test('OT-SES-943: pong timeout at 30 s on a non-closing channel reports overloaded, rejects subsequent send immediately and finishes close with no second wait', () async {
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
      clock.advance(const Duration(milliseconds: 29999));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      expect(closed, isEmpty);
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      expect(closed, [(4007, 'overloaded')]);
      expect(channel.inputCancelled, isTrue);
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

  test('OT-SES-943: pong timeout at 30 s reports overloaded and keeps it when a peer close arrives later on a non-closing channel', () async {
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
      clock.advance(const Duration(seconds: 30));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
      expect(closed, [(4007, 'overloaded')]);
      expect(channel.inputCancelled, isTrue);
      channel.receive(_close(1000, 'done'));
      await _pump();
      expect(closed, [(4007, 'overloaded')]);
      expect(channel.added, hasLength(1));
      expect(channel.added.single[0], 0x8A);
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
      expect(channel.added, hasLength(1));
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943: pong timeout at 30 s stops pumping queued pongs and ignores subsequent pings', () async {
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
      manual.advance(const Duration(milliseconds: 29999));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      manual.advance(const Duration(milliseconds: 1));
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

  test('OT-SES-943: a server ping mid-upload does not trip the 2 s close bound; the pong is timed 30 s from its own write start and reports overloaded on stall', () async {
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
      final upload = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      expect(channel.added, hasLength(1));
      // Server pings 1 s into the upload; the pong queues behind the upload.
      clock.advance(const Duration(seconds: 1));
      channel.receive(_server(0x9, [0x42]));
      await _pump();
      // 5 s later (6 s total, well past 2 s): healthy upload is still alive.
      clock.advance(const Duration(seconds: 5));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      expect(duplex.closeCode, isNull);
      expect(channel.added, hasLength(1));
      // Upload finishes; pong write now starts and stalls on a new flush.
      final firstStall = channel.stall!;
      channel.stall = Completer<void>();
      firstStall.complete();
      await upload;
      await _pump();
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x8A);
      // Pong gets a full 30 s from its own write start (t = 6 s -> t = 36 s).
      // A keep-alive ping at t = 20 s keeps the OT-SES-940 silence timer past t = 36 s
      // without resetting the in-flight pong's 30 s write bound.
      clock.advance(const Duration(seconds: 14));
      channel.receive(_server(0x9, [0x43]));
      await _pump();
      clock.advance(const Duration(milliseconds: 15999));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      expect(duplex.closeCode, isNull);
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      await duplex.whenClosed;
      expect(channel.destroyed.isCompleted, isTrue);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(
        channel.added,
        hasLength(2),
        reason: 'no close frame is sent when aborting a stalled write',
      );
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943: a stalled client data frame write aborts at 30 s from write start with no close frame and reports overloaded', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      final writeFailed = expectLater(write, throwsStateError);
      await _pump();
      expect(channel.added, hasLength(1));
      // A ping at 15 s pushes the OT-SES-940 silence deadline to 45 s, so OT-SES-943 fires first at 30 s.
      clock.advance(const Duration(seconds: 15));
      channel.receive(_server(0x9, []));
      await _pump();
      clock.advance(const Duration(milliseconds: 14999));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      expect(duplex.closeCode, isNull);
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      await duplex.whenClosed;
      await writeFailed;
      expect(channel.destroyed.isCompleted, isTrue);
      expect(channel.inputCancelled, isTrue);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(
        channel.added,
        hasLength(1),
        reason: 'no close frame or queued pong is written after abort',
      );
      channel.stall!.completeError(const SocketException('aborted'));
      channel.stall = null;
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: silence expiring during an in-flight write defers close until the write is taken, then sends an empty close frame and reports going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      // Silence timer was armed at t = 0 for t = 30 s. Write starts at t = 10 s (write bound at t = 40 s).
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      // At t = 30 s silence expires, but the write is still in flight: close is deferred.
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(channel.destroyed.isCompleted, isFalse);
      // Still deferred past 2 s (t = 35 s < t = 40 s write bound).
      clock.advance(const Duration(seconds: 5));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(channel.destroyed.isCompleted, isFalse);
      // Transport takes the write at t = 35 s: deferred silence close fires with empty close frame.
      channel.stall!.complete();
      channel.stall = null;
      await write;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.goingAway);
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      expect(_unmask(channel.added[1]), isEmpty);
      // Advance 2 s for peer close answer bound so close finishes cleanly.
      clock.advance(const Duration(seconds: 2));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: silence expiring during a stalled write that is never taken aborts at the 30 s write bound with no close frame and reports overloaded', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      // Silence timer at t = 30 s; write starts at t = 10 s (write bound at t = 40 s).
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      final writeFailed = expectLater(write, throwsStateError);
      await _pump();
      // Silence passes at t = 30 s: deferred while write is in flight.
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(channel.destroyed.isCompleted, isFalse);
      // At t = 39,999 ms still waiting for the write.
      clock.advance(const Duration(milliseconds: 9999));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(channel.destroyed.isCompleted, isFalse);
      // At t = 40,000 ms the 30 s write bound fires -> abort without close frame, report overloaded.
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      await duplex.whenClosed;
      await writeFailed;
      expect(channel.destroyed.isCompleted, isTrue);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(
        channel.added,
        hasLength(1),
        reason: 'no close frame is sent when OT-SES-943 aborts the transport',
      );
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: tie at t = 30 s (silence and write bound together) reports overloaded for both data frame and pong', () async {
    for (final kind in ['data', 'pong']) {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        channel.stall = Completer<void>();
        Future<void>? writeFailed;
        if (kind == 'data') {
          final stream = await duplex.openStream();
          writeFailed = expectLater(
            stream.write(
              FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
            ),
            throwsStateError,
          );
        } else {
          channel.receive(_server(0x9, [0x01]));
        }
        await _pump();
        expect(channel.added, hasLength(1));
        clock.advance(const Duration(seconds: 30));
        await _pump();
        await duplex.whenClosed;
        if (writeFailed != null) {
          await writeFailed;
        }
        expect(channel.destroyed.isCompleted, isTrue);
        expect(
          duplex.closeCode,
          SessionCloseCode.overloaded,
          reason: '$kind tie at t = 30 s must report overloaded',
        );
        expect(channel.added, hasLength(1));
        channel.stall!.complete();
        channel.stall = null;
        await _pump();
      });
      expect(errors, isEmpty);
    }
  });

  test('OT-SES-943: a write taken at 29,999 ms cancels its 30 s timer and keeps the session healthy', () async {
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
      channel.stall = Completer<void>();
      final send = port.send(Uint8List.fromList([0x01]));
      await _pump();
      clock.advance(const Duration(milliseconds: 29999));
      await _pump();
      channel.stall!.complete();
      channel.stall = null;
      await send;
      // Advancing past 30 s does not fire a stale write timer.
      clock.advance(const Duration(seconds: 5));
      await _pump();
      expect(channel.destroyed.isCompleted, isFalse);
      expect(closed, isEmpty);
      final closing = port.close(1000, 'done');
      await _pump();
      clock.advance(const Duration(seconds: 2));
      await closing;
      await events.cancel();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: pong tie at t = 30 s when write bound fires before re-armed silence timer reports overloaded', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      // At t = 10 s a ping moves lastHeard to 10 s (silence will re-arm at t = 30 s for t = 40 s),
      // while the pong write starts immediately at t = 10 s (write bound scheduled first for t = 40 s).
      clock.advance(const Duration(seconds: 10));
      channel
        ..stall = Completer<void>()
        ..receive(_server(0x9, [0x01]));
      await _pump();
      expect(channel.added, hasLength(1));
      expect(channel.added.single[0], 0x8A);

      // Advance past t = 30 s (re-arms silence for t = 40 s) to t = 39,999 ms.
      clock.advance(const Duration(milliseconds: 29999));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(channel.destroyed.isCompleted, isFalse);

      // At t = 40 s write bound fires first, re-armed silence timer fires second in the same tick.
      clock.advance(const Duration(milliseconds: 1));
      await _pump();
      await duplex.whenClosed;
      expect(channel.destroyed.isCompleted, isTrue);
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(channel.added, hasLength(1));
      channel.stall!.completeError(const SocketException('aborted'));
      channel.stall = null;
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: deferred silence abandons unstarted queued frames behind the taken write', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final first = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      final second = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(1))),
      );
      final secondFailed = expectLater(second, throwsStateError);
      await _pump();
      expect(channel.added, hasLength(1));

      // Silence expires at t = 30 s; first write taken at t = 35 s -> second write abandoned, empty close sent.
      clock.advance(const Duration(seconds: 25));
      await _pump();
      expect(duplex.closeCode, isNull);
      final stall = channel.stall!;
      channel.stall = null;
      stall.complete();
      await first;
      await secondFailed;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.goingAway);
      expect(channel.added, hasLength(2));
      expect(channel.added[0][0], 0x82);
      expect(channel.added[1][0], 0x88);
      expect(_unmask(channel.added[1]), isEmpty);
      clock.advance(const Duration(seconds: 2));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-942: peer close arriving during deferred silence wins and is answered under the 2 s close bound', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      clock.advance(const Duration(seconds: 2));
      channel.receive(_close(4003, 'unauthenticated'));
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.unauthenticated);
      clock.advance(const Duration(seconds: 1));
      final stall = channel.stall!;
      channel.stall = null;
      stall.complete();
      await write;
      await channel.destroyed.future;
      await _pump();
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      final payload = _unmask(channel.added[1]);
      expect((payload[0] << 8) | payload[1], 4003);
      expect(duplex.closeCode, SessionCloseCode.unauthenticated);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-942: same-turn peer close and write flush completion under deferred silence preserves peer close code', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      // Silence expires at t = 30 s while write is in flight.
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // At t = 32 s, peer close and stalled write completion happen in the same turn
      // without awaiting duplex.whenClosed in between.
      clock.advance(const Duration(seconds: 2));
      final stall = channel.stall!;
      channel
        ..stall = null
        ..receive(_close(4003, 'unauthenticated'));
      stall.complete();
      await write;
      await duplex.whenClosed;
      await channel.destroyed.future;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.unauthenticated);
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      final payload = _unmask(channel.added[1]);
      expect((payload[0] << 8) | payload[1], 4003);
      expect(utf8.decode(payload.sublist(2)), 'unauthenticated');
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: _WebSocketDuplex._send does not overwrite a queued peer close when port is already closing or closed', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final port = _QueuedClosePort();
      final duplex = bindWebSocketSession(
        port: port,
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // Peer close is queued synchronously (setting isClosingOrClosed = true) before
      // _events delivers it; write completes in the same turn without invoking onWriteTaken.
      port.stall.complete();
      port.queuePeerClose(4003, 'unauthenticated');
      await write;
      await duplex.whenClosed;
      expect(duplex.closeCode, SessionCloseCode.unauthenticated);
      expect(port.closes, isEmpty);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: same-turn malformed frame and write flush completion under deferred silence reports protocol-violation, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // Server sends malformed frame (RSV1 set) and stalled write completes in the same turn.
      clock.advance(const Duration(seconds: 2));
      final stall = channel.stall!;
      channel
        ..stall = null
        ..receive([0xC2, 0x00]);
      stall.complete();
      await write;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      final payload = _unmask(channel.added[1]);
      expect((payload[0] << 8) | payload[1], 4001);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-900: same-turn text frame and write flush completion under deferred silence reports protocol-violation, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // Server sends text frame (0x81 0x00) and stalled write completes in the same turn.
      clock.advance(const Duration(seconds: 2));
      final stall = channel.stall!;
      channel
        ..stall = null
        ..receive([0x81, 0x00]);
      stall.complete();
      await write;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      final payload = _unmask(channel.added[1]);
      expect((payload[0] << 8) | payload[1], 4001);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-940 + OT-SES-900: same-turn text frame and silence expiry before events delivers reports protocol-violation, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false, sync: true);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      // Synchronous channel runs _onData immediately (delivering WebSocketText synchronously),
      // then silence fires in the same turn.
      channel.receive([0x81, 0x00]);
      clock.advance(const Duration(seconds: 30));
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(channel.added, hasLength(1));
      expect(channel.added.single[0], 0x88);
      final payload = _unmask(channel.added.single);
      expect((payload[0] << 8) | payload[1], 4001);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-900: same-turn refused binary frame (82 00) and write flush completion under deferred silence reports protocol-violation, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // Server sends empty binary frame (0x82 0x00, refused under OT-SES-900) and stalled
      // write completes in the same turn.
      clock.advance(const Duration(seconds: 2));
      final stall = channel.stall!;
      channel
        ..stall = null
        ..receive([0x82, 0x00]);
      stall.complete();
      await write;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      final payload = _unmask(channel.added[1]);
      expect((payload[0] << 8) | payload[1], 4001);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-900: same-turn 20 pings then refused binary frame (82 00) and write flush completion under deferred silence reports protocol-violation, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // Server sends 20 pings followed by an empty binary frame (0x82 0x00) and stalled
      // write completes in the same turn.
      clock.advance(const Duration(seconds: 2));
      final stall = channel.stall!;
      channel
        ..stall = null
        ..receive([
          for (var i = 0; i < 20; i++) ...[0x89, 0x00],
          0x82,
          0x00,
        ]);
      stall.complete();
      await write;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      final closeFrames = [
        for (final frame in channel.added)
          if (frame[0] == 0x88) frame,
      ];
      expect(closeFrames, hasLength(1));
      final payload = _unmask(closeFrames.single);
      expect((payload[0] << 8) | payload[1], 4001);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-940 + OT-SES-900: same-turn refused binary frame (82 00) and silence expiry before events delivers reports protocol-violation, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false, sync: true);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      // Synchronous channel runs _onData immediately (delivering WebSocketBinary synchronously),
      // then silence fires in the same turn.
      channel.receive([0x82, 0x00]);
      clock.advance(const Duration(seconds: 30));
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.protocolViolation);
      expect(channel.added, hasLength(1));
      expect(channel.added.single[0], 0x88);
      final payload = _unmask(channel.added.single);
      expect((payload[0] << 8) | payload[1], 4001);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: valid binary message during deferred silence does not suppress going-away when the stalled write finishes', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      // Valid control DRAIN arrives after silence already expired; stalled write completes in the
      // same turn, so deferred silence still ends the session going-away with an empty close frame.
      clock.advance(const Duration(seconds: 2));
      final stall = channel.stall!;
      channel
        ..stall = null
        ..receive(_server(0x2, WebsocketMessage.write(0, SessionFrame.drain)));
      stall.complete();
      await write;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.goingAway);
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x88);
      expect(_unmask(channel.added[1]), isEmpty);
      clock.advance(const Duration(seconds: 2));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-940: same-turn oversized frame and silence expiry before events delivers reports overloaded, not going-away', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false, sync: true);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      // Synchronous channel runs _onData immediately (marking _events.isClosed = true and
      // queueing WebSocketTooLarge), then silence fires in the same turn before _events delivers.
      // 16 MiB + 9 bytes exceeds SessionLimits.frameCeiling + 8.
      channel.receive([
        0x82,
        127,
        0x00,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x09,
      ]);
      clock.advance(const Duration(seconds: 30));
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.overloaded);
      expect(channel.added, hasLength(1));
      expect(channel.added.single[0], 0x88);
      final payload = _unmask(channel.added.single);
      expect((payload[0] << 8) | payload[1], 4007);
      clock.advance(const Duration(seconds: 2));
      await _pump();
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-943 + OT-SES-940: deferred silence while only a pong write is in flight fires going-away once the pong is taken', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      // Data write starts at t = 5 s and stalls.
      clock.advance(const Duration(seconds: 5));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      await _pump();
      // Ping arrives at t = 10 s (moves lastHeard to 10 s; queues pong behind data write).
      clock.advance(const Duration(seconds: 5));
      channel.receive(_server(0x9, [0x42]));
      await _pump();
      // Data write finishes at t = 25 s; pong write starts now (write bound at t = 55 s) and stalls.
      clock.advance(const Duration(seconds: 15));
      final dataStall = channel.stall!;
      final pongStall = Completer<void>();
      channel.stall = pongStall;
      dataStall.complete();
      await write;
      await _pump();
      expect(channel.added, hasLength(2));
      expect(channel.added[1][0], 0x8A);
      // Silence expires at t = 40 s while only the pong is in flight (_inFlightWrites == 0).
      clock.advance(const Duration(seconds: 15));
      await _pump();
      expect(duplex.closeCode, isNull);
      expect(channel.destroyed.isCompleted, isFalse);
      // Pong is taken at t = 45 s: deferred silence fires with empty close frame and going-away.
      clock.advance(const Duration(seconds: 5));
      channel.stall = null;
      pongStall.complete();
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.goingAway);
      expect(channel.added, hasLength(3));
      expect(channel.added[2][0], 0x88);
      expect(_unmask(channel.added[2]), isEmpty);
      clock.advance(const Duration(seconds: 2));
      await _pump();
      expect(channel.destroyed.isCompleted, isTrue);
    });
    expect(errors, isEmpty);
  });

  group('S2: stalled flush succeeding after destroy fails with WebSocketSendFailed and skips onWriteTaken', () {
    for (final (
          label,
          Future<void> Function(IoWebSocketPort, FakeChannel, ManualClock)
          trigger,
        )
        in [
          (
            'local close 2 s timeout',
            (
              IoWebSocketPort port,
              FakeChannel channel,
              ManualClock clock,
            ) async {
              final closing = port.close(1000, 'done');
              await _pump();
              clock.advance(const Duration(seconds: 2));
              await closing;
            },
          ),
          (
            'peer close 2 s timeout',
            (
              IoWebSocketPort port,
              FakeChannel channel,
              ManualClock clock,
            ) async {
              channel.receive(_close(4007, 'overloaded'));
              await _pump();
              clock.advance(const Duration(seconds: 2));
              await _pump();
            },
          ),
          (
            'peer FIN (input done)',
            (
              IoWebSocketPort port,
              FakeChannel channel,
              ManualClock clock,
            ) async {
              channel.closeInput();
              await _pump();
            },
          ),
        ]) {
      test(
        'flush succeeding after destroy via $label reports WebSocketSendFailed and skips onWriteTaken',
        () async {
          final errors = await _uncaught(() async {
            final clock = ManualClock(DateTime.utc(2026, 12, 18));
            final channel = FakeChannel(closeInputOnDestroy: false);
            final port = IoWebSocketPort(channel, Random(1), clock: clock);
            var writeTakenCalls = 0;
            port.onWriteTaken = () => writeTakenCalls++;
            final events = port.events.listen((_) {});
            channel.stall = Completer<void>();
            final send = port.send(Uint8List.fromList([0x01]));
            final sendFailed = expectLater(
              send,
              throwsA(
                isA<WebSocketSendFailed>().having(
                  (e) => e.message,
                  'message',
                  'the connection is closed',
                ),
              ),
            );
            await _pump();
            await trigger(port, channel, clock);
            expect(channel.destroyed.isCompleted, isTrue);
            // Simulate dart:io Socket.flush() resolving successfully after Socket.destroy().
            channel.stall!.complete();
            channel.stall = null;
            await sendFailed;
            await _pump();
            expect(writeTakenCalls, 0);
            await events.cancel();
          });
          expect(errors, isEmpty);
        },
      );
    }
  });

  group('OT-SES-940: incomplete inbound message deadline', () {
    test('client-side ws-partial-message-is-no-activity: fragmented message plus pings ends at 30 s from first byte with empty close frame and going-away', () async {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        // Server starts a fragmented binary message (FIN=0) and never finishes it.
        channel.receive([0x02, 0x03, 0x01, 0x02, 0x03]);
        await _pump();
        // Server keeps sending pings every ~15 s: pings must not reset the incomplete-message timer.
        clock.advance(const Duration(milliseconds: 14999));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(milliseconds: 14999));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, isNull);
        expect(channel.destroyed.isCompleted, isFalse);
        // At 30,000 ms from the first byte, OT-SES-940 closes with an empty close frame.
        clock.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        final closeFrames = [
          for (final frame in channel.added)
            if (frame[0] == 0x88) frame,
        ];
        expect(closeFrames, hasLength(1));
        expect(_unmask(closeFrames.single), isEmpty);
        clock.advance(const Duration(seconds: 2));
        await _pump();
        expect(channel.destroyed.isCompleted, isTrue);
      });
      expect(errors, isEmpty);
    });

    test('OT-SES-940: incomplete message is timed from its first byte even when the first fragment header is split across chunks', () async {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        // First byte of a fragmented binary frame arrives at t = 0.
        channel.receive([0x02]);
        await _pump();
        // Rest of the FIN=0 fragment arrives at t = 20 s; ping arrives at t = 25 s.
        clock.advance(const Duration(seconds: 20));
        channel.receive([0x03, 0x01, 0x02, 0x03]);
        await _pump();
        clock.advance(const Duration(seconds: 5));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(milliseconds: 4999));
        await _pump();
        expect(duplex.closeCode, isNull);
        // At t = 30 s (30 s from the first byte at t = 0, not from t = 20 s), closes going-away.
        clock.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        clock.advance(const Duration(seconds: 2));
        await _pump();
      });
      expect(errors, isEmpty);
    });

    test('OT-SES-940: completing a fragmented message clears its timer; a new message started in the same chunk gets its own 30 s', () async {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        final whole = WebsocketMessage.write(0, SessionFrame.drain);
        // Message 1 starts at t = 0 (first byte of a valid control DRAIN frame).
        channel.receive([0x02, 1, whole[0]]);
        await _pump();
        // At t = 20 s, one chunk finishes message 1 AND starts incomplete message 2.
        clock.advance(const Duration(seconds: 20));
        channel.receive([
          0x80,
          whole.length - 1,
          ...whole.sublist(1),
          0x02,
          0x02,
          0x01,
          0x02,
        ]);
        await _pump();
        // Pings keep general silence alive at t = 30 s and t = 45 s.
        clock.advance(const Duration(seconds: 10));
        channel.receive(_server(0x9, []));
        await _pump();
        expect(
          duplex.closeCode,
          isNull,
          reason: 'message 1 finished at t = 20 s; message 2 only started at t = 20 s',
        );
        clock.advance(const Duration(seconds: 15));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(milliseconds: 4999));
        await _pump();
        expect(duplex.closeCode, isNull);
        // At t = 50 s (30 s after message 2 started at t = 20 s), closes going-away.
        clock.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        clock.advance(const Duration(seconds: 2));
        await _pump();
      });
      expect(errors, isEmpty);
    });

    test('OT-SES-940 + OT-SES-943: incomplete message expiring during an in-flight write defers close until the write is taken', () async {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        final stream = await duplex.openStream();
        // Incomplete message starts at t = 0.
        channel.receive([0x02, 0x03, 0x01, 0x02, 0x03]);
        await _pump();
        // Data write starts at t = 10 s and stalls (write bound at t = 40 s).
        clock.advance(const Duration(seconds: 10));
        channel.stall = Completer<void>();
        final write = stream.write(
          FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
        );
        await _pump();
        // Ping at t = 15 s keeps general silence alive past t = 30 s, but incomplete message expires at t = 30 s.
        clock.advance(const Duration(seconds: 5));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(seconds: 15));
        await _pump();
        // Deferred because the data write is still in flight.
        expect(duplex.closeCode, isNull);
        expect(channel.destroyed.isCompleted, isFalse);
        // Write is taken at t = 35 s -> empty close frame, going-away.
        clock.advance(const Duration(seconds: 5));
        final stall = channel.stall!;
        channel.stall = null;
        stall.complete();
        await write;
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        final closeFrames = [
          for (final frame in channel.added)
            if (frame[0] == 0x88) frame,
        ];
        expect(closeFrames, hasLength(1));
        expect(_unmask(closeFrames.single), isEmpty);
        clock.advance(const Duration(seconds: 2));
        await _pump();
        expect(channel.destroyed.isCompleted, isTrue);
      });
      expect(errors, isEmpty);
    });

    test('OT-SES-940: backward wall-clock step during an incomplete message does not extend the 30 s bound', () async {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        // Incomplete binary message starts at t = 0.
        channel.receive([0x02, 0x01, 0x00]);
        await _pump();
        // Wall clock steps back one hour at t = 10 s while monotonic timers keep ticking;
        // server keeps pinging at t = 15 s and t = 29 s.
        clock
          ..advance(const Duration(seconds: 10))
          ..stepWallClock(const Duration(hours: -1))
          ..advance(const Duration(seconds: 5));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(milliseconds: 14999));
        channel.receive(_server(0x9, []));
        await _pump();
        expect(duplex.closeCode, isNull);
        // At 30,000 ms monotonic from the first byte, closes going-away with empty close frame.
        clock.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        final closeFrames = [
          for (final frame in channel.added)
            if (frame[0] == 0x88) frame,
        ];
        expect(closeFrames, hasLength(1));
        expect(_unmask(closeFrames.single), isEmpty);
        clock.advance(const Duration(seconds: 2));
        await _pump();
        expect(channel.destroyed.isCompleted, isTrue);
      });
      expect(errors, isEmpty);
    });

    test('OT-SES-940: incomplete message already started before binding still closes at 30 s despite pings and a wall-clock step', () async {
      final errors = await _uncaught(() async {
        final clock = ManualClock(DateTime.utc(2026, 12, 18));
        final channel = FakeChannel(closeInputOnDestroy: false, sync: true);
        final port = IoWebSocketPort(channel, Random(1), clock: clock);
        // First fragment arrives before bindWebSocketSession is called.
        channel.receive([0x02, 0x01, 0x00]);
        expect(port.hasIncompleteMessage, isTrue);
        final duplex = bindWebSocketSession(
          port: port,
          codec: SessionCodecKind.json,
          clock: clock,
        );
        clock
          ..advance(const Duration(seconds: 10))
          ..stepWallClock(const Duration(hours: -1))
          ..advance(const Duration(seconds: 5));
        channel.receive(_server(0x9, []));
        await _pump();
        clock.advance(const Duration(milliseconds: 14999));
        await _pump();
        expect(duplex.closeCode, isNull);
        clock.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        final closeFrames = [
          for (final frame in channel.added)
            if (frame[0] == 0x88) frame,
        ];
        expect(closeFrames, hasLength(1));
        expect(_unmask(closeFrames.single), isEmpty);
        clock.advance(const Duration(seconds: 2));
        await _pump();
        expect(channel.destroyed.isCompleted, isTrue);
      });
      expect(errors, isEmpty);
    });

    test('OT-SES-940: a clock that throws on re-arming the incomplete-message timer keeps the earlier timer active', () async {
      final errors = await _uncaught(() async {
        final base = ManualClock(DateTime.utc(2026, 12, 18));
        // Call 1: initial silence timer (t = 0); call 2: incomplete-message timer for message 1
        // (t = 0); call 3: silence re-arm when message 1 completes (t = 20 s -> due t = 50 s);
        // call 4: incomplete-message re-arm for message 2 (t = 20 s) -> throws.
        final clock = _CountingClock(base, failOnCall: 4);
        final channel = FakeChannel(closeInputOnDestroy: false);
        final duplex = bindWebSocketSession(
          port: IoWebSocketPort(channel, Random(1), clock: clock),
          codec: SessionCodecKind.json,
          clock: clock,
        );
        final whole = WebsocketMessage.write(0, SessionFrame.drain);
        channel.receive([0x02, 1, whole[0]]);
        await _pump();
        base.advance(const Duration(seconds: 20));
        channel.receive([
          0x80,
          whole.length - 1,
          ...whole.sublist(1),
          0x02,
          0x02,
          0x01,
          0x02,
        ]);
        await _pump();
        expect(duplex.closeCode, isNull);
        // Earlier incomplete-message timer from t = 0 still fires at t = 30 s, 20 s before the
        // re-armed silence timer at t = 50 s.
        base.advance(const Duration(milliseconds: 9999));
        await _pump();
        expect(duplex.closeCode, isNull);
        base.advance(const Duration(milliseconds: 1));
        await _pump();
        expect(duplex.closeCode, SessionCloseCode.goingAway);
        await duplex.whenClosed;
        final closeFrames = [
          for (final frame in channel.added)
            if (frame[0] == 0x88) frame,
        ];
        expect(closeFrames, hasLength(1));
        expect(_unmask(closeFrames.single), isEmpty);
        base.advance(const Duration(seconds: 2));
        await _pump();
        expect(channel.destroyed.isCompleted, isTrue);
      });
      expect(errors, [isA<StateError>()]);
    });
  });

  test('OT-SES-943 + OT-SES-942: transport failure on an in-flight write during deferred silence ends going-away with no trailing close frame', () async {
    final errors = await _uncaught(() async {
      final clock = ManualClock(DateTime.utc(2026, 12, 18));
      final channel = FakeChannel(closeInputOnDestroy: false);
      final duplex = bindWebSocketSession(
        port: IoWebSocketPort(channel, Random(1), clock: clock),
        codec: SessionCodecKind.json,
        clock: clock,
      );
      final stream = await duplex.openStream();
      clock.advance(const Duration(seconds: 10));
      channel.stall = Completer<void>();
      final write = stream.write(
        FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
      );
      final writeFailed = expectLater(write, throwsStateError);
      await _pump();
      clock.advance(const Duration(seconds: 20));
      await _pump();
      expect(duplex.closeCode, isNull);
      clock.advance(const Duration(seconds: 5));
      final stall = channel.stall!;
      channel.stall = null;
      stall.completeError(const SocketException('broken pipe'));
      await writeFailed;
      await duplex.whenClosed;
      await _pump();
      expect(duplex.closeCode, SessionCloseCode.goingAway);
      expect(channel.destroyed.isCompleted, isTrue);
      expect(channel.inputCancelled, isTrue);
      expect(
        channel.added,
        hasLength(1),
        reason: 'no close frame follows a failed partial write',
      );
    });
    expect(errors, isEmpty);
  });

  test('OT-SES-942 + OT-SES-943: write bound expiring during an already-started close aborts without emitting overloaded', () async {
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
      channel.stall = Completer<void>();
      final send = port.send(Uint8List.fromList([0x01]));
      final sendFailed = expectLater(send, throwsA(isA<WebSocketSendFailed>()));
      await _pump();
      clock.advance(const Duration(seconds: 29));
      var closeDone = false;
      final closing = port
          .close(1000, 'done')
          .then<void>((_) => closeDone = true);
      await _pump();
      clock.advance(const Duration(seconds: 1));
      await _pump();
      await closing;
      await sendFailed;
      expect(closeDone, isTrue);
      expect(channel.destroyed.isCompleted, isTrue);
      expect(channel.inputCancelled, isTrue);
      expect(
        closed,
        [(null, '')],
        reason: 'existing close stands; no spurious 4007 overloaded event is emitted',
      );
      expect(channel.added, hasLength(1));
      channel.stall!.complete();
      channel.stall = null;
      await _pump();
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
      'OT-SES-943: SessionClock.schedule throwing $label synchronously on send tears down, cancels input, and skips writing',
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
          channel.stall = Completer<void>();
          await expectLater(
            port.send(Uint8List.fromList([0x01])),
            throwsA(same(error)),
          );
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
      'OT-SES-943: SessionClock.schedule throwing $label synchronously on inbound ping tears down and surfaces the defect',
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
        expect(errors, [same(error)]);
      },
    );

    test(
      'OT-SES-942: SessionClock.schedule throwing $label synchronously on inbound peer close preserves the close code and surfaces the defect',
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
        expect(errors, [same(error)]);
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
