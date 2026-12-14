// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';
import 'dart:typed_data';

import 'websocket_port.dart';

/// What the browser `WebSocket` reports to the page, reduced to what a [BrowserWebSocketPort] reads.
sealed class BrowserSocketEvent {
  const BrowserSocketEvent();
}

/// The `open` event: the upgrade succeeded.
final class BrowserSocketOpened extends BrowserSocketEvent {
  /// The one open event.
  const BrowserSocketOpened();
}

/// A `message` event. [bytes] is null for a text message.
final class BrowserSocketMessage extends BrowserSocketEvent {
  /// A message holding [bytes], or a text message when [bytes] is null.
  const BrowserSocketMessage(this.bytes);

  /// The bytes of a binary message (`binaryType` is `arraybuffer`), or null for text.
  final Uint8List? bytes;
}

/// The `close` event, with the code and the reason the page reads.
final class BrowserSocketClosed extends BrowserSocketEvent {
  /// A close the page read as [code] and [reason].
  const BrowserSocketClosed(this.code, this.reason);

  /// The code the page reads: 1005 when the close frame carried no status code, 1006 when the
  /// connection ended with no close frame (a refused upgrade included).
  final int code;

  /// The reason, empty when there was none.
  final String reason;
}

/// The browser `WebSocket` as the port sees it. The adapter over `package:web` sets `binaryType` to
/// `arraybuffer`; a test double plays the browser.
abstract interface class BrowserSocket {
  /// The events of the socket, in order. It ends after [BrowserSocketClosed]. Listen once.
  Stream<BrowserSocketEvent> get events;

  /// The `protocol` the server chose, read after [BrowserSocketOpened]; empty when it chose none.
  String get protocol;

  /// `send` of one binary message. The browser queues it; it throws when the socket is not open.
  void send(Uint8List message);

  /// `close()` with no arguments when [code] is null (a close frame with no status code), else
  /// `close(code, reason)`.
  void close(int? code, String reason);
}

/// A [WebSocketPort] over the browser `WebSocket` (issue 66).
///
/// The page never sees a ping or a pong, so [observesControlFrames] is false and the 30 s silence close of
/// OT-SES-940 is not armed. A close the page reads as 1005 (a close frame with no status code) or 1006 (a
/// connection that ended with no close frame) is reported as a close with no status code, `going-away`;
/// neither is read as a code of the table (OT-SES-940, OT-SES-242).
///
/// [send] returns once the browser queued the bytes. The browser's only backpressure signal is
/// `bufferedAmount`, which the port does not judge: what a page may queue is not bounded here.
final class BrowserWebSocketPort implements WebSocketPort {
  /// A port over a browser socket that has already opened.
  BrowserWebSocketPort(this._socket) {
    _socket.events.listen(
      _onEvent,
      onDone: () => _finish(const WebSocketClosed(null, '')),
    );
  }

  final BrowserSocket _socket;
  final StreamController<WebSocketEvent> _events =
      StreamController<WebSocketEvent>();
  bool _closeSent = false;
  bool _ended = false;

  @override
  bool get observesControlFrames => false;

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  Future<void> send(Uint8List message) async {
    if (_closeSent || _ended) {
      throw const WebSocketSendFailed('the connection is closed');
    }
    try {
      _socket.send(message);
    } on Object catch (e) {
      // The browser throws `InvalidStateError` when the socket is no longer open.
      throw WebSocketSendFailed('the browser refused the send: $e');
    }
  }

  @override
  Future<void> close(int? code, String reason) async {
    if (_closeSent) {
      return;
    }
    _closeSent = true;
    if (!_ended) {
      _socket.close(code, reason);
    }
  }

  void _onEvent(BrowserSocketEvent event) {
    switch (event) {
      case BrowserSocketOpened():
        break;
      case BrowserSocketMessage(:final bytes):
        _emit(bytes == null ? const WebSocketText() : WebSocketBinary(bytes));
      case BrowserSocketClosed(:final code, :final reason):
        final noStatus = code == 1005 || code == 1006;
        _finish(
          WebSocketClosed(noStatus ? null : code, noStatus ? '' : reason),
        );
    }
  }

  void _emit(WebSocketEvent event) {
    if (!_events.isClosed) {
      _events.add(event);
    }
  }

  /// Ends the events once with [closed]; a socket that ends with no close event is a close with no
  /// status code.
  void _finish(WebSocketClosed closed) {
    _ended = true;
    if (!_events.isClosed) {
      _events
        ..add(closed)
        ..close();
    }
  }
}
