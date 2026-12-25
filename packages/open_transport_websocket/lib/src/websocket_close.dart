import 'package:open_transport/session.dart';

import 'websocket_port.dart';

/// The WebSocket close code of a session close (spec/session.md section 4.7): 1000 for `done`, and
/// 4000 plus the session code for the others.
int webSocketCloseCode(SessionCloseCode code) =>
    code == SessionCloseCode.done ? 1000 : 4000 + code.wire;

/// Maps a WebSocket close onto a session close code (OT-SES-240, OT-SES-242, OT-SES-941).
///
/// A close with no status code (a null [code]: a close frame with no payload, or a connection that
/// ended with no close frame) is not a session close and is `going-away`, and so is 1000 with an empty reason: the close
/// that a stack writes when it is given no code (RFC 6455 section 5.5.1), which is no `done` close (OT-SES-242). 1000 with
/// the reason `done` is `done`; 4001 to 4009 with the code's name as the reason is that code. Every other code, a code
/// of the table with another reason, and the codes RFC 6455 keeps off the wire (1005, 1006, 1015) are
/// `protocol-violation`.
SessionCloseCode mapWebSocketClose(int? code, String reason) {
  if (code == null || (code == 1000 && reason.isEmpty)) {
    return SessionCloseCode.goingAway;
  }
  for (final candidate in SessionCloseCode.values) {
    if (webSocketCloseCode(candidate) == code && candidate.reason == reason) {
      return candidate;
    }
  }
  return SessionCloseCode.protocolViolation;
}

/// Package-internal hook implemented by ports that track started non-close wire writes (OT-SES-943)
/// and incomplete inbound messages (OT-SES-940), so the session duplex can defer a silence close
/// until an in-flight write is taken or aborts `overloaded`, and enforce the 30 s bound from the
/// first byte of an incomplete message regardless of interleaved pings and pongs.
abstract interface class WriteTrackablePort implements WebSocketPort {
  /// Whether a non-close frame write (binary or pong) is currently in flight on the transport.
  bool get hasWriteInFlight;

  /// Whether the port has already started closing or ended, so a close, malformed, or too-large
  /// event must not be overwritten by a silence close firing in the same turn.
  bool get isClosingOrClosed;

  /// Whether bytes of an inbound data message have arrived that is not yet whole.
  bool get hasIncompleteMessage;

  /// Invoked synchronously when a started non-close frame write is taken by the transport.
  set onWriteTaken(void Function()? callback);

  /// Invoked synchronously when an incomplete inbound message starts (`true`, including a new
  /// message started in the same chunk after a previous message completed) or ends (`false`).
  set onIncompleteMessage(void Function(bool started)? callback);
}
