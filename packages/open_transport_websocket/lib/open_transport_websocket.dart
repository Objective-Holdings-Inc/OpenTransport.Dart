// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The WebSocket fallback of an OpenTransport session (spec/session.md section 11).
///
/// One WebSocket carries every stream of a session: each binary message is a shortest QUIC varint
/// stream id and one session frame (OT-SES-900). `connectWebSocketSession` upgrades over `dart:io` on
/// the VM and over the browser `WebSocket` in a page, and returns a `DuplexSession` for
/// `SessionClient`; `bindWebSocketSession` binds one over any `WebSocketPort`.
library;

export 'src/browser_port.dart';
export 'src/connect.dart';
export 'src/upgrade.dart' show WebSocketConnectException, WebSocketRefusal;
export 'src/websocket_duplex.dart';
export 'src/websocket_port.dart';
