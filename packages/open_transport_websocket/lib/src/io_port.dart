import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'rfc6455.dart';
import 'upgrade.dart';
import 'websocket_port.dart';

/// How long a close frame we send, and the peer's answer to it, may take (the bound of the C# host).
const Duration _closeBound = Duration(seconds: 2);

/// Upgrades [url] (`ws` or `wss`) over `dart:io` and returns the port and the protocol the server
/// answered.
///
/// The request carries `Sec-WebSocket-Protocol` with [protocols] and nothing that could be read as a
/// credential: no `Authorization`, no cookie, no query (OT-SES-013). It sends no `Origin`: a native
/// client is not a browser (OT-SES-012). Redirects are not followed.
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout,
) async {
  final random = Random.secure();
  final key = base64.encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
  final client = HttpClient()..userAgent = null;
  final HttpClientResponse response;
  try {
    response = await _request(client, url, key, protocols).timeout(timeout);
  } on TimeoutException {
    client.close(force: true);
    throw WebSocketConnectException('the upgrade timed out: $url');
  }
  final String? protocol;
  try {
    protocol = WebSocketUpgrade.judge(
      status: response.statusCode,
      header: (name) => response.headers[name],
      key: key,
    );
  } on WebSocketConnectException {
    client.close(force: true);
    rethrow;
  }
  final socket = await response.detachSocket();
  client.close();
  return (IoWebSocketPort(_SocketChannel(socket), random), protocol);
}

Future<HttpClientResponse> _request(
  HttpClient client,
  Uri url,
  String key,
  List<String> protocols,
) async {
  final request = await client.openUrl(
    'GET',
    url.replace(scheme: url.scheme == 'wss' ? 'https' : 'http'),
  );
  request
    ..followRedirects = false
    ..persistentConnection = false;
  request.headers
    ..removeAll(HttpHeaders.acceptEncodingHeader)
    ..set(HttpHeaders.connectionHeader, 'Upgrade')
    ..set(HttpHeaders.upgradeHeader, 'websocket')
    ..set('Sec-WebSocket-Version', '13')
    ..set('Sec-WebSocket-Key', key)
    ..set('Sec-WebSocket-Protocol', protocols.join(', '));
  return request.close();
}

/// The bytes under an [IoWebSocketPort]: the socket the HTTP client detached after the 101, or a
/// test double.
abstract interface class ByteChannel {
  /// The bytes the peer sends. Listened to once.
  Stream<Uint8List> get input;

  /// Queues [bytes] to send.
  void add(Uint8List bytes);

  /// Completes when the queued bytes were taken by the transport.
  Future<void> flush();

  /// Ends the connection at once.
  void destroy();
}

final class _SocketChannel implements ByteChannel {
  _SocketChannel(this._socket);

  final Socket _socket;

  @override
  Stream<Uint8List> get input => _socket;

  @override
  void add(Uint8List bytes) => _socket.add(bytes);

  @override
  Future<void> flush() => _socket.flush();

  @override
  void destroy() => _socket.destroy();
}

/// RFC 6455 over a [ByteChannel].
///
/// A ping is answered with a pong, but at most one pong waits for the transport at a time: pings that
/// arrive meanwhile are answered once, with the payload of the most recent (RFC 6455 section 5.5.3), so
/// a peer that floods pings and stops reading holds one pong, not one per ping.
final class IoWebSocketPort implements WebSocketPort {
  /// A port over a byte channel; the random source makes the masks.
  IoWebSocketPort(this._channel, this._random) {
    _channel.input.listen(_onData, onError: _onError, onDone: _onDone);
  }

  final ByteChannel _channel;
  final Random _random;
  final Rfc6455Reader _reader = Rfc6455Reader(SessionLimits.frameCeiling + 8);
  final StreamController<WebSocketEvent> _events =
      StreamController<WebSocketEvent>();
  final Completer<void> _ended = Completer<void>();
  Future<void> _tail = Future<void>.value();
  Uint8List? _pongPayload;
  bool _ponging = false;
  bool _closeSent = false;
  bool _closeReceived = false;

  @override
  bool get observesControlFrames => true;

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  Future<void> send(Uint8List message) async {
    if (_closeSent || _ended.isCompleted) {
      throw const WebSocketSendFailed('the connection is closed');
    }
    try {
      await _write(Rfc6455Writer.binary(message, _mask()));
    } on IOException {
      throw const WebSocketSendFailed('the transport failed under the write');
    } on StateError {
      // The socket's sink closed with the connection.
      throw const WebSocketSendFailed('the connection is closed');
    }
  }

  @override
  Future<void> close(int? code, String reason) async {
    if (_closeSent) {
      return;
    }
    _closeSent = true;
    if (!_ended.isCompleted) {
      await _writeOwn(Rfc6455Writer.close(code, reason, _mask()));
    }
    if (!_closeReceived) {
      // The peer answers with its own close frame and ends the connection (RFC 6455 section 5.5.1).
      await _ended.future.timeout(_closeBound, onTimeout: () {});
    }
    _channel.destroy();
    _finish();
  }

  Uint8List _mask() =>
      Uint8List.fromList([for (var i = 0; i < 4; i++) _random.nextInt(256)]);

  /// Writes in call order; each caller gets the outcome of its own write.
  Future<void> _write(Uint8List bytes) {
    final next = _tail.then((_) {
      _channel.add(bytes);
      return _channel.flush();
    });
    // The chain only orders the writes. A failed write fails its own caller through `next`.
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// A write of our own (a pong, a close) that no caller waits on. A connection that fails under it
  /// is reported once, by the end of the input stream; a write the peer does not take within the
  /// bound ends the connection.
  Future<void> _writeOwn(Uint8List bytes) async {
    try {
      await _write(bytes).timeout(_closeBound);
    } on TimeoutException {
      _channel.destroy();
    } on IOException {
      // The connection failed (a socket or a TLS error); the end of the input stream reports it.
    } on StateError {
      // The socket's sink is already closed; the end of the input stream reports it.
    }
  }

  /// Answers the most recent ping; one pong at a time is with the transport.
  void _answerPing(Uint8List payload) {
    _pongPayload = payload;
    if (!_ponging) {
      unawaited(_pumpPongs());
    }
  }

  Future<void> _pumpPongs() async {
    _ponging = true;
    while (!_closeSent) {
      final payload = _pongPayload;
      if (payload == null) {
        break;
      }
      _pongPayload = null;
      await _writeOwn(Rfc6455Writer.pong(payload, _mask()));
    }
    _ponging = false;
  }

  void _onData(Uint8List chunk) {
    for (final event in _reader.add(chunk)) {
      switch (event) {
        case WebSocketPing(:final payload):
          if (!_closeSent) {
            _answerPing(payload);
          }
        case WebSocketClosed(:final code, :final reason):
          _closeReceived = true;
          if (!_closeSent) {
            _closeSent = true;
            unawaited(_answerClose(code, reason));
          }
        case WebSocketBinary() ||
            WebSocketText() ||
            WebSocketPong() ||
            WebSocketMalformed() ||
            WebSocketTooLarge():
          break;
      }
      _emit(event);
    }
    if (_reader.stopped && !_events.isClosed) {
      unawaited(_events.close());
    }
  }

  /// Echoes the status of the peer's close (RFC 6455 section 5.5.1), then ends the connection.
  Future<void> _answerClose(int? code, String reason) async {
    await _writeOwn(Rfc6455Writer.close(code, reason, _mask()));
    _channel.destroy();
  }

  void _onError(Object error) {
    // A socket or TLS error ends the connection with no close frame: no status (OT-SES-242).
    _channel.destroy();
    _finish();
  }

  void _onDone() {
    _channel.destroy();
    _finish();
  }

  void _emit(WebSocketEvent event) {
    if (!_events.isClosed) {
      _events.add(event);
    }
  }

  /// Ends the connection once. When no close frame was read, the end is a close with no status
  /// code (OT-SES-242).
  void _finish() {
    if (!_ended.isCompleted) {
      _ended.complete();
    }
    if (!_events.isClosed) {
      _events
        ..add(const WebSocketClosed(null, ''))
        ..close();
    }
  }
}
