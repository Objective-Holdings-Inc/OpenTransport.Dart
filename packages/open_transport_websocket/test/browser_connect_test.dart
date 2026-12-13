// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The real browser `WebSocket` under `connectWebSocketSession` (issue 66), in Chrome. With no server to reach,
// it proves the path a page can prove alone: the adapter opens a socket, and a connection that fails (here a
// name that cannot resolve, RFC 6761 `.invalid`) is WebSocketConnectException with no status, because a page
// never sees the status of a refused upgrade.
@TestOn('browser')
library;

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';

void main() {
  test('a connection the browser cannot make is WebSocketConnectException with no status', () async {
    await expectLater(
      connectWebSocketSession(
        url: Uri.parse('wss://no-such-host.invalid/desk-ws'),
        codec: SessionCodecKind.messagePack,
        connectTimeout: const Duration(seconds: 20),
      ),
      throwsA(
        isA<WebSocketConnectException>().having(
          (e) => e.status,
          'status',
          isNull,
        ),
      ),
    );
  });
}
