// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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
/// a loopback host, and a query, a fragment, userinfo or port 0 is refused (OT-SES-013).
///
/// The upgrade offers the token of [codec] in `Sec-WebSocket-Protocol` (OT-SES-010) and carries no
/// credential and no `Origin`. An answer that is not 101 throws [WebSocketConnectException] with its
/// status ([WebSocketConnectException.refusal] names the refusal of OT-SES-005). A 101 that names no
/// token, or one the client did not offer, is closed `protocol-violation` and throws.
///
/// The client answers every ping with a pong and sends no ping itself (OT-SES-940). A session that
/// receives nothing, not even a ping, for 30 s closes the connection with a close frame that carries no
/// status code, and reports `going-away`. [clock] times that silence.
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
}) async {
  final checked = BaseAddress.resolve(explicit: url);
  if (checked.scheme != 'ws' && checked.scheme != 'wss') {
    throw ArgumentError.value(
      url,
      'url',
      'a WebSocket session URL is ws or wss',
    );
  }
  final offered = [ProtocolTokens.of(codec)];
  final (port, answered) = await impl.openWebSocket(
    checked,
    offered,
    connectTimeout,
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
