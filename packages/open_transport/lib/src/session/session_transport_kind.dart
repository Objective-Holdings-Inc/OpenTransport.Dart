/// The session transports of OT-CAT-061.
///
/// The WebTransport binding itself is a later slice; this names the rules that differ.
enum SessionTransportKind {
  /// WebTransport: bidirectional client-opened streams, no `RESET` frame.
  webTransport,

  /// WebSocket fallback: stream id plus one frame per message, `RESET` allowed.
  webSocket,
}
