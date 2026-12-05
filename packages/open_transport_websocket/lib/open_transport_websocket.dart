/// The WebSocket fallback of an OpenTransport session (spec/session.md section 11).
///
/// One WebSocket carries every stream of a session: each binary message is a shortest QUIC varint
/// stream id and one session frame (OT-SES-900). `connectWebSocketSession` upgrades over `dart:io`
/// and returns a `DuplexSession` for `SessionClient`; `bindWebSocketSession` binds one over any
/// `WebSocketPort`.
library;

export 'src/connect.dart';
export 'src/rfc6455.dart';
export 'src/upgrade.dart';
export 'src/websocket_close.dart';
export 'src/websocket_duplex.dart';
export 'src/websocket_port.dart';
