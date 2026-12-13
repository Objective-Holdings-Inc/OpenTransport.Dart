// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'websocket_port.dart';

/// A platform with neither `dart:io` nor JS interop has no WebSocket to open.
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout,
) {
  throw UnsupportedError(
    'connectWebSocketSession requires dart:io or a browser ($url, ${protocols.length} protocols, $timeout)',
  );
}
