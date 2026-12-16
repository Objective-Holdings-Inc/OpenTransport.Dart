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
///
/// [timeout] bounds the whole upgrade: the connection, the answer and taking over its socket. Every
/// failure throws [WebSocketConnectException]: a refused answer with its status, a connection, TLS or
/// HTTP failure and the timeout without one. The HTTP client is closed on every path, and a socket
/// taken over after the deadline is destroyed. [clock] times the 2 s close bound (OT-SES-942).
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout, {
  SessionClock clock = const SystemSessionClock(),
}) async {
  final random = Random.secure();
  final key = base64.encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
  final client = HttpClient()..userAgent = null;
  final attempt = _Attempt();
  var upgraded = false;
  try {
    final (socket, protocol) = await _upgrade(
      client,
      url,
      key,
      protocols,
      attempt,
    ).timeout(timeout);
    upgraded = true;
    return (
      IoWebSocketPort(_SocketChannel(socket), random, clock: clock),
      protocol,
    );
  } on TimeoutException {
    attempt.abandoned = true;
    throw WebSocketConnectException('the upgrade timed out: $url');
  } on SocketException catch (e) {
    throw WebSocketConnectException('the connection failed: ${e.message}');
  } on HandshakeException catch (e) {
    throw WebSocketConnectException('the TLS handshake failed: ${e.message}');
  } on HttpException catch (e) {
    throw WebSocketConnectException('the HTTP exchange failed: ${e.message}');
  } finally {
    // After a 101 the socket is detached and no longer the client's; on any failure the client's
    // connections are ended at once.
    client.close(force: !upgraded);
  }
}

/// Whether the caller gave up on an upgrade: a socket taken over after that is destroyed.
final class _Attempt {
  bool abandoned = false;
}

Future<(Socket, String?)> _upgrade(
  HttpClient client,
  Uri url,
  String key,
  List<String> protocols,
  _Attempt attempt,
) async {
  final response = await _request(client, url, key, protocols);
  final protocol = WebSocketUpgrade.judge(
    status: response.statusCode,
    header: (name) => response.headers[name],
    key: key,
  );
  final socket = await response.detachSocket();
  if (attempt.abandoned) {
    socket.destroy();
  }
  return (socket, protocol);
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
  /// A port over a byte channel; the random source makes the masks, and `clock` times the 2 s close bound (OT-SES-942).
  IoWebSocketPort(
    this._channel,
    this._random, {
    this._clock = const SystemSessionClock(),
  }) {
    _subscription = _channel.input.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
    );
  }

  final ByteChannel _channel;
  final Random _random;
  final SessionClock _clock;
  late final StreamSubscription<Uint8List> _subscription;
  final Rfc6455Reader _reader = Rfc6455Reader(SessionLimits.frameCeiling + 8);
  final StreamController<WebSocketEvent> _events =
      StreamController<WebSocketEvent>();
  final Completer<void> _ended = Completer<void>();
  Future<void> _tail = Future<void>.value();
  Uint8List? _pongPayload;
  bool _ponging = false;
  bool _closeSent = false;
  bool _closeReceived = false;
  bool _destroyed = false;

  @override
  bool get observesControlFrames => true;

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  Future<void> send(Uint8List message) async {
    if (_closeSent || _destroyed || _ended.isCompleted) {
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
    try {
      var wroteClose = false;
      if (!_destroyed && !_ended.isCompleted) {
        wroteClose = await _writeOwn(
          Rfc6455Writer.close(code, reason, _mask()),
          isClose: true,
        );
      }
      if (wroteClose && !_closeReceived && !_destroyed && !_ended.isCompleted) {
        // The peer answers with its own close frame and ends the connection (RFC 6455 section 5.5.1).
        await _withinCloseBound(_ended.future);
      }
    } finally {
      _destroy();
      _finish();
    }
  }

  void _destroy() {
    if (_destroyed) {
      return;
    }
    _destroyed = true;
    _channel.destroy();
  }

  Uint8List _mask() =>
      Uint8List.fromList([for (var i = 0; i < 4; i++) _random.nextInt(256)]);

  /// Writes in call order; each caller gets the outcome of its own write.
  ///
  /// Once the connection is destroyed, or once a close has started for any frame other than the
  /// close frame itself, a queued write is abandoned without reaching the transport (OT-SES-942).
  Future<void> _write(Uint8List bytes, {bool isClose = false}) {
    final next = _tail.then((_) {
      if (_destroyed || (!isClose && _closeSent)) {
        throw StateError('the connection is closed');
      }
      _channel.add(bytes);
      return _channel.flush();
    });
    // The chain only orders the writes. A failed write fails its own caller through `next`.
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Waits for [operation] for at most [_closeBound] on [_clock], returning true on timeout.
  ///
  /// Attaches completion and error handlers directly to [operation] so a settlement after the
  /// timeout is ignored and never escapes as an unhandled async error.
  Future<bool> _withinCloseBound(Future<void> operation) {
    final done = Completer<bool>();
    final SessionTimer timer;
    try {
      timer = _clock.schedule(_closeBound, () {
        if (!done.isCompleted) {
          done.complete(true);
        }
      });
    } on Object {
      unawaited(operation.then<void>((_) {}, onError: (Object _) {}));
      rethrow;
    }
    operation.then<void>(
      (_) {
        timer.cancel();
        if (!done.isCompleted) {
          done.complete(false);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        if (!done.isCompleted) {
          done.completeError(error, stackTrace);
        }
      },
    );
    return done.future;
  }

  /// A write of our own (a pong, a close) that no caller waits on. Returns true only when the
  /// write finished within the bound; a write the peer does not take within the bound ends the
  /// connection.
  Future<bool> _writeOwn(Uint8List bytes, {bool isClose = false}) async {
    final Future<bool> bounded;
    try {
      bounded = _withinCloseBound(_write(bytes, isClose: isClose));
    } on Object {
      // Destroy synchronously before the queued `_tail.then` microtask can call `_channel.add`.
      _destroy();
      rethrow;
    }
    try {
      if (await bounded) {
        _destroy();
        return false;
      }
      return true;
    } on IOException {
      // The connection failed (a socket or a TLS error); the end of the input stream reports it.
      return false;
    } on StateError {
      // The socket's sink is already closed, or the write was abandoned on close; the end of the input stream reports it.
      return false;
    } on Object {
      _destroy();
      rethrow;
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
    try {
      while (!_closeSent && !_destroyed && !_ended.isCompleted) {
        final payload = _pongPayload;
        if (payload == null) {
          break;
        }
        _pongPayload = null;
        if (!await _writeOwn(Rfc6455Writer.pong(payload, _mask()))) {
          break;
        }
      }
    } on Object {
      // Wire-triggered via `unawaited(_pumpPongs())`; tear down cleanly so no error escapes to the zone.
      _destroy();
      _finish();
    } finally {
      _ponging = false;
    }
  }

  void _onData(Uint8List chunk) {
    (int?, String)? pendingClose;
    for (final event in _reader.add(chunk)) {
      switch (event) {
        case WebSocketPing(:final payload):
          if (!_closeSent && !_destroyed && !_ended.isCompleted) {
            _answerPing(payload);
          }
        case WebSocketClosed(:final code, :final reason):
          _closeReceived = true;
          if (!_closeSent) {
            _closeSent = true;
            pendingClose = (code, reason);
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
    if (pendingClose != null) {
      unawaited(_answerClose(pendingClose.$1, pendingClose.$2));
    }
  }

  /// Echoes the status of the peer's close (RFC 6455 section 5.5.1), then ends the connection. A code
  /// an endpoint may not send (1004 to 1006, 1015, below 1000, 1016 to 2999, above 4999; RFC 6455
  /// section 7.4) is not echoed: the answer then carries no status code.
  Future<void> _answerClose(int? code, String reason) async {
    try {
      if (!_destroyed && !_ended.isCompleted) {
        final sendable = code != null && _isSendable(code);
        await _writeOwn(
          Rfc6455Writer.close(
            sendable ? code : null,
            sendable ? reason : '',
            _mask(),
          ),
          isClose: true,
        );
      }
    } on Object {
      // Wire-triggered via `unawaited(_answerClose(...))`; teardown runs in `finally` so no error escapes to the zone.
      return;
    } finally {
      _destroy();
      _finish();
    }
  }

  static bool _isSendable(int code) =>
      (code >= 1000 && code <= 1003) ||
      (code >= 1007 && code <= 1014) ||
      (code >= 3000 && code <= 4999);

  void _onError(Object error) {
    // A socket or TLS error ends the connection with no close frame: no status (OT-SES-242).
    _destroy();
    _finish();
  }

  void _onDone() {
    _destroy();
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
    unawaited(_subscription.cancel());
    if (!_events.isClosed) {
      _events
        ..add(const WebSocketClosed(null, ''))
        ..close();
    }
  }
}
