import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'port_stub.dart'
    if (dart.library.io) 'io_port.dart'
    if (dart.library.js_interop) 'web_port.dart'
    as impl;
import 'upgrade.dart';
import 'websocket_close.dart';
import 'websocket_duplex.dart';

/// Opens a session on the WebSocket fallback (spec/session.md section 11).
///
/// [url] is the only address used: the `ws` or `wss` URL of `/<mount>-ws` (OT-SES-001). It is
/// injected; there is no default host and no default port. Take it from `BaseAddress.resolve`
/// (an explicit `Uri`, else `OT_BASE_ADDRESS`, else the configuration value
/// `OpenTransport:BaseAddress`); its rule is applied here too, so `ws` is refused unless the host is
/// a loopback host, and a query, a fragment, or userinfo is refused (OT-SES-013). Port 0 is refused
/// when a raw string is passed to `BaseAddress.resolve` (`Uri.parse` drops `:0` from `ws` and `wss`
/// addresses before a `Uri` reaches this function).
///
/// For `wss` on the VM, the client connects over HTTP/2 using RFC 8441 Extended CONNECT when the
/// peer negotiates `h2` via TLS ALPN and advertises `SETTINGS_ENABLE_CONNECT_PROTOCOL = 1`, falling
/// back to HTTP/1.1 only when the peer does not advertise `h2` or Extended CONNECT.
///
/// The upgrade offers the token of [codec] in `Sec-WebSocket-Protocol` (OT-SES-010) and carries no
/// credential and no `Origin`. A refused answer throws [WebSocketConnectException] with its status
/// ([WebSocketConnectException.refusal] names the refusal of OT-SES-005). An accepted upgrade that
/// names no token, or one the client did not offer, is closed `protocol-violation` and throws.
///
/// [serverCertificateHashes] pins the leaf TLS certificate by its 32-byte SHA-256 hash on the VM
/// (`wss` only). Each entry must be 32 bytes.
///
/// The client answers every ping with a pong and sends no ping itself (OT-SES-940). A session that
/// receives no whole message, ping or pong for 30 s, or whose inbound message has not arrived whole
/// 30 s after its first byte regardless of interleaved pings and pongs, closes the connection with
/// a close frame that carries no status code, and reports `going-away`; if silence expires while a
/// frame write is in flight, that close waits until the write is taken or the 30 s per-frame write
/// bound aborts the transport as `overloaded`, whichever comes first (OT-SES-943). [clock] times
/// that silence and, on the VM, the 2 s close bound (OT-SES-942) and the 30 s frame write bound
/// (OT-SES-943).
///
/// On the VM the upgrade runs over `dart:io`. In a page it is the browser `WebSocket` (issue 66): the
/// browser sends its own `Origin` and no other header of ours, answers pings itself and hides them, so
/// the 30 s silence close is not armed, and a refused upgrade throws [WebSocketConnectException] with no
/// status, because a page cannot see it (see the package README).
Future<DuplexSession> connectWebSocketSession({
  required Uri url,
  required SessionCodecKind codec,
  Duration connectTimeout = const Duration(seconds: 15),
  SessionClock clock = const SystemSessionClock(),
  List<Uint8List> serverCertificateHashes = const [],
}) async {
  final checked = BaseAddress.resolve(explicit: url);
  if (checked.scheme != 'ws' && checked.scheme != 'wss') {
    throw ArgumentError.value(
      url,
      'url',
      'a WebSocket session URL is ws or wss',
    );
  }
  for (final hash in serverCertificateHashes) {
    if (hash.length != 32) {
      throw ArgumentError.value(
        serverCertificateHashes,
        'serverCertificateHashes',
        'each certificate hash must be 32 bytes (SHA-256)',
      );
    }
  }
  if (serverCertificateHashes.isNotEmpty && checked.scheme != 'wss') {
    throw ArgumentError.value(
      serverCertificateHashes,
      'serverCertificateHashes',
      'serverCertificateHashes requires a wss URL',
    );
  }
  final offered = [ProtocolTokens.of(codec)];
  final (port, answered) = await impl.openWebSocket(
    checked,
    offered,
    connectTimeout,
    clock: clock,
    serverCertificateHashes: serverCertificateHashes,
  );
  final answer = SessionConnect.tryAcceptAnswer(offered, answered);
  if (!answer.accepted) {
    const code = SessionCloseCode.protocolViolation;
    await port.close(webSocketCloseCode(code), code.reason);
    throw const WebSocketConnectException(
      "the server's protocol is not one the client offered (OT-SES-010)",
    );
  }
  return bindWebSocketSession(port: port, codec: codec, clock: clock);
}
