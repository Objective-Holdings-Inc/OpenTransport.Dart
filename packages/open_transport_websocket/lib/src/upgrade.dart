import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The refusals a server answers an upgrade with: a status and no body (OT-SES-005).
enum WebSocketRefusal {
  /// 400: a malformed request (a query string, no supported protocol token, or a credential carrier
  /// of OT-SES-013).
  malformed(400),

  /// 403: an `Origin` the server does not allow (OT-SES-012).
  origin(403),

  /// 404: a path that is not `/<mount>-ws` (OT-SES-001).
  path(404),

  /// 503: the server takes no more sessions, at its session cap or while it drains.
  unavailable(503);

  const WebSocketRefusal(this.status);

  /// The HTTP status of the refusal.
  final int status;

  /// The refusal whose [status] is [value], or null when OT-SES-005 names no refusal with it.
  static WebSocketRefusal? of(int value) {
    for (final refusal in values) {
      if (refusal.status == value) {
        return refusal;
      }
    }
    return null;
  }
}

/// The WebSocket upgrade failed, or the server refused it. No session exists.
final class WebSocketConnectException implements Exception {
  /// A failed upgrade described by [message]; [status] is the HTTP status when the server answered
  /// with something other than 101 (HTTP/1.1) or 200 (HTTP/2 RFC 8441).
  const WebSocketConnectException(this.message, {this.status});

  /// The failure text. It never carries a credential: the upgrade carries none (OT-SES-013).
  final String message;

  /// The HTTP status of an answer that was not 101 (HTTP/1.1) or 200 (HTTP/2), or null.
  final int? status;

  /// The refusal of OT-SES-005 that [status] names, or null for any other status and for a failure
  /// that has no status.
  WebSocketRefusal? get refusal {
    final value = status;
    return value == null ? null : WebSocketRefusal.of(value);
  }

  @override
  String toString() => 'WebSocketConnectException: $message';
}

/// The client side of the RFC 6455 opening handshake: the key, and the judgement of the answer.
abstract final class WebSocketUpgrade {
  static const String _guid = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

  /// The `Sec-WebSocket-Accept` a server answers [key] with (RFC 6455 section 4.2.2).
  static String acceptFor(String key) =>
      base64.encode(sha1.convert(ascii.encode(key + _guid)).bytes);

  /// Judges the answer to an upgrade that sent [key], and returns the `Sec-WebSocket-Protocol` the
  /// server answered, or null when it answered none or more than one.
  ///
  /// [header] gives every value of a response header, or null when the header is absent. A status
  /// other than 101 throws [WebSocketConnectException] with that status, whatever the body. A 101
  /// without `Upgrade: websocket`, without `upgrade` in `Connection`, with a wrong
  /// `Sec-WebSocket-Accept`, or with any `Sec-WebSocket-Extensions` (the client offers none) throws
  /// too (RFC 6455 section 4.1). Whether the protocol is one the client offered is the caller's
  /// check (OT-SES-010), because a wrong one is closed `protocol-violation` on the open socket.
  static String? judge({
    required int status,
    required List<String>? Function(String name) header,
    required String key,
  }) {
    if (status != 101) {
      throw WebSocketConnectException(
        _refused(status, expected: 101),
        status: status,
      );
    }
    final upgrade = _single(header('upgrade'));
    if (upgrade == null || upgrade.toLowerCase() != 'websocket') {
      throw const WebSocketConnectException(
        'the 101 answer does not upgrade to websocket',
      );
    }
    final connection = header('connection') ?? const [];
    final tokens = [
      for (final value in connection)
        for (final token in value.split(',')) token.trim().toLowerCase(),
    ];
    if (!tokens.contains('upgrade')) {
      throw const WebSocketConnectException(
        'the 101 answer has no Connection: upgrade',
      );
    }
    if (_single(header('sec-websocket-accept')) != acceptFor(key)) {
      throw const WebSocketConnectException(
        'the 101 answer has a wrong Sec-WebSocket-Accept',
      );
    }
    if (header('sec-websocket-extensions') != null) {
      throw const WebSocketConnectException(
        'the 101 answer names an extension the client did not offer',
      );
    }
    final values = header('sec-websocket-protocol');
    if (values == null || values.length != 1) {
      return null;
    }
    final protocol = values.single;
    if (protocol.contains(',')) {
      return null;
    }
    return protocol;
  }

  /// Judges the response to an RFC 8441 Extended CONNECT over HTTP/2, and returns the
  /// `sec-websocket-protocol` the server answered, or null when it answered none or more than one.
  ///
  /// A status other than 200 throws [WebSocketConnectException] with that status. A 200 with any
  /// `sec-websocket-extensions` (the client offers none) throws with no status.
  static String? judgeHttp2({
    required int status,
    required List<String>? Function(String name) header,
  }) {
    if (status != 200) {
      throw WebSocketConnectException(
        _refused(status, expected: 200),
        status: status,
      );
    }
    if (header('sec-websocket-extensions') != null) {
      throw const WebSocketConnectException(
        'the 200 answer names an extension the client did not offer',
      );
    }
    final values = header('sec-websocket-protocol');
    if (values == null || values.length != 1) {
      return null;
    }
    final protocol = values.single;
    if (protocol.contains(',')) {
      return null;
    }
    return protocol;
  }

  static String? _single(List<String>? values) {
    if (values == null || values.length != 1) {
      return null;
    }
    return values.single.trim();
  }

  static String _refused(int status, {required int expected}) =>
      switch (WebSocketRefusal.of(status)) {
        WebSocketRefusal.malformed =>
          'the server refused the upgrade as malformed (400, OT-SES-005)',
        WebSocketRefusal.origin =>
          'the server refused the Origin of the upgrade (403, OT-SES-012)',
        WebSocketRefusal.path =>
          'the server has no session at this path (404, OT-SES-001)',
        WebSocketRefusal.unavailable =>
          'the server takes no more sessions (503, OT-SES-005)',
        null => 'the server answered the upgrade with $status, not $expected',
      };
}
