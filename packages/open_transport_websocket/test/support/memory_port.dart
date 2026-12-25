import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';

/// A [WebSocketPort] in memory: the test reads what the client sent and delivers what the server
/// sends, as whole messages.
final class MemoryPort implements WebSocketPort {
  /// A port that reports pings and pongs when [observesControlFrames] is true.
  MemoryPort({this.observesControlFrames = true});

  @override
  final bool observesControlFrames;

  final StreamController<WebSocketEvent> _events =
      StreamController<WebSocketEvent>();
  final Queue<Uint8List> _sent = Queue<Uint8List>();
  Completer<void>? _arrived;

  /// The close frames the client sent: the code (null for no status code) and the reason.
  final List<(int?, String)> closes = [];

  /// When set, a send waits for it: a socket the peer has stopped reading.
  Completer<void>? stall;

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  Future<void> send(Uint8List message) async {
    if (closes.isNotEmpty || _events.isClosed) {
      throw const WebSocketSendFailed('the connection is closed');
    }
    final stall = this.stall;
    if (stall != null) {
      await stall.future;
    }
    _sent.add(Uint8List.fromList(message));
    final arrived = _arrived;
    _arrived = null;
    arrived?.complete();
  }

  @override
  Future<void> close(int? code, String reason) async {
    if (closes.isNotEmpty) {
      return;
    }
    closes.add((code, reason));
    await end(null, '');
  }

  /// Delivers [event] from the server.
  void deliver(WebSocketEvent event) => _events.add(event);

  /// Delivers one binary message holding [streamId] and [frame], written with [WebsocketMessage].
  void deliverFrame(int streamId, SessionFrame frame) =>
      deliver(WebSocketBinary(WebsocketMessage.write(streamId, frame)));

  /// Ends the connection with a close of [code] and [reason].
  Future<void> end(int? code, String reason) async {
    if (!_events.isClosed) {
      _events.add(WebSocketClosed(code, reason));
      await _events.close();
    }
  }

  /// The next message the client sent, read back with [WebsocketMessage.tryRead]. Waits for it.
  Future<WebsocketRead> next() async => _decode(await nextRaw());

  /// The next message the client has already sent, or null when it sent nothing more. Never waits.
  WebsocketRead? takeNow() =>
      _sent.isEmpty ? null : _decode(_sent.removeFirst());

  /// The raw bytes of the next message the client sent. Waits for it.
  Future<Uint8List> nextRaw() async {
    while (_sent.isEmpty) {
      await (_arrived ??= Completer<void>()).future;
    }
    return _sent.removeFirst();
  }

  static WebsocketRead _decode(Uint8List bytes) {
    final read = WebsocketMessage.tryRead(bytes, SessionLimits.messagePayload);
    if (read.reason != FrameReason.none) {
      throw StateError('The client sent a message that is not OT-SES-900.');
    }
    return read;
  }
}

/// A [SessionClock] the test advances by hand.
///
/// Timers run on a monotonic offset, so [stepWallClock] can jump [utcNow] backward or forward
/// independently of scheduled timers.
final class ManualClock implements SessionClock {
  /// A clock at [utcNow].
  ManualClock(this._now);

  DateTime _now;
  Duration _monotonic = Duration.zero;
  final List<_Timer> _timers = [];

  @override
  DateTime get utcNow => _now;

  /// Jumps [utcNow] by [delta] without advancing monotonic timers.
  void stepWallClock(Duration delta) {
    _now = _now.add(delta);
  }

  @override
  SessionTimer schedule(Duration delay, void Function() callback) {
    final effective = delay < Duration.zero ? Duration.zero : delay;
    final timer = _Timer(_monotonic + effective, callback);
    _timers.add(timer);
    return timer;
  }

  /// Moves the clock by [delta] and runs every timer that is due, in due order.
  void advance(Duration delta) {
    final targetMonotonic = _monotonic + delta;
    while (true) {
      final due =
          _timers
              .where((t) => !t.cancelled && t.due <= targetMonotonic)
              .toList()
            ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) {
        break;
      }
      final timer = due.first;
      _timers.remove(timer);
      final step = timer.due - _monotonic;
      _monotonic = timer.due;
      _now = _now.add(step);
      timer.callback();
    }
    final remaining = targetMonotonic - _monotonic;
    _monotonic = targetMonotonic;
    _now = _now.add(remaining);
  }
}

final class _Timer implements SessionTimer {
  _Timer(this.due, this.callback);

  final Duration due;
  final void Function() callback;
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;
}
