// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

/// What a [WebSocketPort] reports from the peer.
sealed class WebSocketEvent {
  const WebSocketEvent();
}

/// A whole binary message.
final class WebSocketBinary extends WebSocketEvent {
  /// A message holding [bytes].
  const WebSocketBinary(this.bytes);

  /// The message bytes.
  final Uint8List bytes;
}

/// A text message. A session message is binary only (OT-SES-900).
final class WebSocketText extends WebSocketEvent {
  /// The one text event.
  const WebSocketText();
}

/// A ping, already answered with a pong by the port (RFC 6455 section 5.5.2).
final class WebSocketPing extends WebSocketEvent {
  /// A ping that carried [payload].
  const WebSocketPing(this.payload);

  /// The ping payload, at most 125 bytes. The keep-alive ping of OT-SES-940 carries none.
  final Uint8List payload;
}

/// A pong.
final class WebSocketPong extends WebSocketEvent {
  /// The one pong event.
  const WebSocketPong();
}

/// The peer's close frame, or the end of the connection.
final class WebSocketClosed extends WebSocketEvent {
  /// A close with [code] and [reason]. A null [code] is a close frame with no status code, or a
  /// connection that ended with no close frame.
  const WebSocketClosed(this.code, this.reason);

  /// The status code on the wire, or null when there was none.
  final int? code;

  /// The close reason, empty when there was none.
  final String reason;
}

/// A frame that breaks RFC 6455 for a server-to-client frame. The connection is failed.
final class WebSocketMalformed extends WebSocketEvent {
  /// The one malformed event.
  const WebSocketMalformed();
}

/// A message larger than the largest session message. Nothing above it is buffered.
final class WebSocketTooLarge extends WebSocketEvent {
  /// The one too-large event.
  const WebSocketTooLarge();
}

/// An upgraded WebSocket as the session duplex sees it: whole messages in, whole messages out.
///
/// The native port speaks RFC 6455 itself, so it sees pings and pongs and can send a close frame with
/// no status code. A browser `WebSocket` hides pings and pongs from the page.
abstract interface class WebSocketPort {
  /// Whether [events] reports [WebSocketPing] and [WebSocketPong]. When it does not, the 30 s silence
  /// close of OT-SES-940 cannot be judged: a session with no traffic would close although the server's
  /// pings keep arriving.
  bool get observesControlFrames;

  /// The events of the peer, in order. It ends after a [WebSocketClosed], a [WebSocketMalformed] or a
  /// [WebSocketTooLarge]. Listen once.
  Stream<WebSocketEvent> get events;

  /// Sends one binary message. Messages go out in the order of the calls. The future completes when the
  /// transport took the bytes, and also when the port itself ended the connection while the send waited
  /// on a stalled socket (its close timeout or a silence close): the bytes are then not delivered, and
  /// the session already holds its close code. It fails only with [WebSocketSendFailed], when the
  /// connection is closed or the transport fails; the port then ends [events] with its close.
  Future<void> send(Uint8List message);

  /// Sends a close frame and ends the connection. A null [code] sends a close frame with no status code
  /// and no reason (OT-SES-940). A second call does nothing.
  Future<void> close(int? code, String reason);
}

/// A [WebSocketPort.send] that could not be done: the connection is closed or its transport failed.
final class WebSocketSendFailed implements Exception {
  /// A failed send described by [message].
  const WebSocketSendFailed(this.message);

  /// The failure text.
  final String message;

  @override
  String toString() => 'WebSocketSendFailed: $message';
}
