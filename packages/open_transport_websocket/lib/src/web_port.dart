// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'browser_port.dart';
import 'upgrade.dart';
import 'websocket_port.dart';

/// Opens a browser `WebSocket` to [url] offering [protocols] and returns the port once it is open, and
/// the protocol the server chose.
///
/// The page cannot set a header: the browser sends its own `Origin`, which the server judges
/// (OT-SES-012), and nothing else of ours but the protocol tokens. [timeout] bounds the wait for
/// `open`. A refused upgrade is hidden from a page (the browser reports `error` and a close with 1006),
/// so every failure throws [WebSocketConnectException] with no status.
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout,
) async {
  final socket = _JsSocket(
    web.WebSocket(url.toString(), [for (final p in protocols) p.toJS].toJS),
  );
  try {
    await socket.opened.timeout(timeout);
  } on TimeoutException {
    socket.close(null, '');
    throw WebSocketConnectException('the upgrade timed out: $url');
  }
  final protocol = socket.protocol;
  return (BrowserWebSocketPort(socket), protocol.isEmpty ? null : protocol);
}

final class _JsSocket implements BrowserSocket {
  _JsSocket(this._socket) {
    _socket
      ..binaryType = 'arraybuffer'
      ..onopen = ((web.Event _) {
        _events.add(const BrowserSocketOpened());
        if (!_opened.isCompleted) {
          _opened.complete();
        }
      }).toJS
      ..onmessage = ((web.MessageEvent event) {
        final data = event.data;
        _events.add(
          BrowserSocketMessage(
            data.isA<JSArrayBuffer>()
                ? (data as JSArrayBuffer).toDart.asUint8List()
                : null,
          ),
        );
      }).toJS
      ..onclose = ((web.CloseEvent event) {
        if (!_opened.isCompleted) {
          _opened.completeError(
            const WebSocketConnectException(
              'the upgrade was refused or the connection failed; a page does not see the status',
            ),
          );
        }
        _events.add(BrowserSocketClosed(event.code, event.reason));
        unawaited(_events.close());
      }).toJS;
  }

  final web.WebSocket _socket;
  final Completer<void> _opened = Completer<void>();

  // Buffers the events until the port listens.
  final StreamController<BrowserSocketEvent> _events =
      StreamController<BrowserSocketEvent>();

  /// Completes on `open`; fails when the socket closes first.
  Future<void> get opened => _opened.future;

  @override
  Stream<BrowserSocketEvent> get events => _events.stream;

  @override
  String get protocol => _socket.protocol;

  @override
  void send(Uint8List message) => _socket.send(message.toJS);

  @override
  void close(int? code, String reason) {
    if (code == null) {
      _socket.close();
    } else {
      _socket.close(code, reason);
    }
  }
}
