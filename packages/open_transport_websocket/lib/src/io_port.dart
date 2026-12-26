import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:open_transport/session.dart';

import 'http2.dart';
import 'rfc6455.dart';
import 'upgrade.dart';
import 'websocket_close.dart';
import 'websocket_port.dart';

/// How long a close frame we send, and the peer's answer to it, may take (OT-SES-942).
const Duration _closeBound = Duration(seconds: 2);

/// How long a started frame write (binary or pong) may wait for the transport to take it (OT-SES-943).
const Duration _writeBound = Duration(seconds: 30);

/// Upgrades [url] (`ws` or `wss`) over `dart:io` and returns the port and the protocol the server
/// answered.
///
/// For `wss`, the client negotiates TLS ALPN `['h2', 'http/1.1']` and uses RFC 8441 Extended
/// CONNECT over HTTP/2 whenever the server negotiates `h2` and advertises
/// `SETTINGS_ENABLE_CONNECT_PROTOCOL = 1`, falling back to HTTP/1.1 only when the peer does not
/// advertise `h2` or Extended CONNECT.
///
/// The request carries `Sec-WebSocket-Protocol` with [protocols] and nothing that could be read as a
/// credential: no `Authorization`, no cookie, no query (OT-SES-013). It sends no `Origin`: a native
/// client is not a browser (OT-SES-012). Redirects are not followed.
///
/// [timeout] bounds the whole upgrade: the connection, the answer and taking over its socket. Every
/// failure throws [WebSocketConnectException]: a refused answer with its status, a connection, TLS or
/// HTTP failure and the timeout without one. [clock] times the 2 s close bound (OT-SES-942) and
/// the 30 s frame write bound (OT-SES-943).
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout, {
  SessionClock clock = const SystemSessionClock(),
  List<Uint8List> serverCertificateHashes = const [],
}) async {
  final random = Random.secure();
  final attempt = _Attempt();
  try {
    final (channel, protocol) =
        await (url.scheme == 'wss'
                ? _openWss(
                    url,
                    protocols,
                    random,
                    attempt,
                    serverCertificateHashes: serverCertificateHashes,
                  )
                : _openHttp1(url, protocols, random, attempt))
            .timeout(timeout);
    if (attempt.abandoned) {
      channel.destroy();
      throw WebSocketConnectException('the upgrade timed out: $url');
    }
    return (IoWebSocketPort(channel, random, clock: clock), protocol);
  } on TimeoutException {
    attempt.abandon();
    throw WebSocketConnectException('the upgrade timed out: $url');
  } on SocketException catch (e) {
    throw WebSocketConnectException('the connection failed: ${e.message}');
  } on HandshakeException catch (e) {
    throw WebSocketConnectException('the TLS handshake failed: ${e.message}');
  } on TlsException catch (e) {
    throw WebSocketConnectException('the TLS handshake failed: ${e.message}');
  } on HttpException {
    throw const WebSocketConnectException('the HTTP exchange failed');
  } on IOException catch (e) {
    throw WebSocketConnectException('the connection failed: $e');
  }
}

/// Resolves the target TCP port for a `wss://` [url], mapping port-less `wss://` to 443 via
/// `https://` without embedding a port literal.
int resolveWssPort(Uri url) => url.replace(scheme: 'https').port;

/// Whether [proxyDirective] (from [HttpClient.findProxyFromEnvironment]) permits a direct
/// HTTP/2 TLS connection rather than an HTTP proxy tunnel.
bool shouldUseDirectHttp2(String proxyDirective) =>
    proxyDirective.trim().toUpperCase() == 'DIRECT';

/// A parsed HTTP proxy hop from a PAC-style proxy directive.
typedef ProxyHop = ({String host, int port, String? credentials});

final RegExp _invalidProxyAuthorityChar = RegExp(r'[\s\x00-\x1F\x7F]');

/// Parses a PAC-style [proxyDirective] (from [HttpClient.findProxyFromEnvironment]) into an
/// ordered list of hops, where `null` means a direct connection (`DIRECT`) and a [ProxyHop] names
/// an HTTP `PROXY` host, port, and optional `user:password` credentials.
///
/// Throws [WebSocketConnectException] with a static message (never echoing the directive or
/// credentials) if an entry uses an unsupported scheme or is malformed.
List<ProxyHop?> parseProxyDirectives(String proxyDirective) {
  if (proxyDirective.contains('\r') || proxyDirective.contains('\n')) {
    throw const WebSocketConnectException('malformed proxy directive');
  }
  final entries = proxyDirective
      .split(';')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (entries.isEmpty) {
    return const [null];
  }
  final hops = <ProxyHop?>[];
  for (final entry in entries) {
    final upper = entry.toUpperCase();
    if (upper == 'DIRECT') {
      hops.add(null);
      continue;
    }
    if (!upper.startsWith('PROXY ')) {
      throw const WebSocketConnectException('unsupported proxy directive');
    }
    final rawAuthority = entry.substring(6).trim();
    if (rawAuthority.isEmpty ||
        _invalidProxyAuthorityChar.hasMatch(rawAuthority)) {
      throw const WebSocketConnectException('malformed proxy directive');
    }
    String? credentials;
    final String hostPort;
    final at = rawAuthority.lastIndexOf('@');
    if (at >= 0) {
      credentials = rawAuthority.substring(0, at);
      hostPort = rawAuthority.substring(at + 1);
      if (credentials.isEmpty ||
          !credentials.contains(':') ||
          hostPort.isEmpty) {
        throw const WebSocketConnectException('malformed proxy directive');
      }
    } else {
      hostPort = rawAuthority;
    }
    if (hostPort.endsWith(':')) {
      throw const WebSocketConnectException('malformed proxy directive');
    }
    final parsed = Uri.tryParse('http://$hostPort');
    if (parsed == null ||
        parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.path.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment ||
        parsed.port <= 0 ||
        parsed.port > 65535) {
      throw const WebSocketConnectException('malformed proxy directive');
    }
    hops.add((host: parsed.host, port: parsed.port, credentials: credentials));
  }
  return hops;
}

/// Verifies that the peer certificate returned by [readPeerCertificate] matches at least one
/// SHA-256 hash in [expectedHashes].
///
/// Fails closed with [WebSocketConnectException] if the socket closed before its certificate could
/// be read (Dart's `RawSecureSocket.peerCertificate` throws [TypeError] or [StateError] when the
/// underlying TLS filter is already torn down), if reading fails with an [IOException], or if the
/// certificate is absent or does not match.
void verifyPeerCertificatePins(
  X509Certificate? Function() readPeerCertificate,
  List<Uint8List> expectedHashes,
) {
  if (expectedHashes.isEmpty) {
    return;
  }
  final X509Certificate? peer;
  try {
    peer = readPeerCertificate();
  } on TypeError {
    throw const WebSocketConnectException(
      'the TLS connection closed before peer certificate verification',
    );
  } on StateError {
    throw const WebSocketConnectException(
      'the TLS connection closed before peer certificate verification',
    );
  } on IOException catch (e) {
    throw WebSocketConnectException(
      'the TLS connection failed during peer certificate verification: $e',
    );
  }
  if (peer == null || !_matchesAnyHash(peer.der, expectedHashes)) {
    throw const WebSocketConnectException(
      'the server certificate did not match any pinned hash',
    );
  }
}

/// Owns every in-flight connection resource for one upgrade attempt so a timeout cancels and
/// destroys the live TCP/raw socket, connect task, TLS socket, or HTTP client immediately.
final class _Attempt {
  bool abandoned = false;
  ConnectionTask<Socket>? _connectTask;
  ConnectionTask<RawSocket>? _rawConnectTask;
  Socket? _socket;
  RawSocket? _rawSocket;
  RawSecureSocket? _rawSecureSocket;
  HttpClient? _client;

  void trackConnect(ConnectionTask<Socket>? task) {
    _connectTask = task;
    if (abandoned && task != null) {
      task.cancel();
    }
  }

  void trackRawConnect(ConnectionTask<RawSocket>? task) {
    _rawConnectTask = task;
    if (abandoned && task != null) {
      task.cancel();
    }
  }

  void trackRawSocket(Socket? socket) {
    _socket = socket;
    if (abandoned && socket != null) {
      socket.destroy();
    }
  }

  void trackNativeRawSocket(RawSocket? socket) {
    _rawSocket = socket;
    if (abandoned && socket != null) {
      unawaited(socket.close());
    }
  }

  void trackRawSecureSocket(RawSecureSocket? socket) {
    _rawSecureSocket = socket;
    if (abandoned && socket != null) {
      unawaited(socket.close());
    }
  }

  void trackClient(HttpClient? client) {
    _client = client;
    if (abandoned && client != null) {
      client.close(force: true);
    }
  }

  static const Duration _forceCloseLimit = Duration(milliseconds: 250);

  void abandon() {
    if (abandoned) {
      return;
    }
    abandoned = true;
    _connectTask?.cancel();
    _connectTask = null;
    _rawConnectTask?.cancel();
    _rawConnectTask = null;
    final rawSecure = _rawSecureSocket;
    _rawSecureSocket = null;
    final raw = _rawSocket;
    _rawSocket = null;
    if (rawSecure != null) {
      if (raw != null) {
        final forceTimer = Timer(_forceCloseLimit, () {
          unawaited(raw.close().then<void>((_) {}, onError: (Object _) {}));
        });
        unawaited(
          rawSecure
              .close()
              .then<void>((_) {}, onError: (Object _) {})
              .whenComplete(forceTimer.cancel),
        );
      } else {
        unawaited(rawSecure.close().then<void>((_) {}, onError: (Object _) {}));
      }
    } else if (raw != null) {
      unawaited(raw.close().then<void>((_) {}, onError: (Object _) {}));
    }
    _socket?.destroy();
    _socket = null;
    _client?.close(force: true);
    _client = null;
  }
}

const int _maxHttpHeaderBytes = 16 * 1024;

/// Formats the `host:port` authority used in an HTTP `CONNECT` request for [targetUrl], bracketing
/// IPv6 host literals.
String formatProxyConnectAuthority(Uri targetUrl) {
  final host = targetUrl.host.contains(':')
      ? '[${targetUrl.host}]'
      : targetUrl.host;
  return '$host:${resolveWssPort(targetUrl)}';
}

/// Builds the ASCII HTTP/1.1 `CONNECT` request bytes for tunneling [targetUrl] through an HTTP
/// proxy, attaching `Proxy-Authorization: Basic ...` when [credentials] are provided.
Uint8List buildProxyConnectRequest(Uri targetUrl, {String? credentials}) {
  final authority = formatProxyConnectAuthority(targetUrl);
  final request = StringBuffer()
    ..write('CONNECT $authority HTTP/1.1\r\n')
    ..write('Host: $authority\r\n');
  if (credentials != null) {
    final token = base64.encode(utf8.encode(credentials));
    request.write('Proxy-Authorization: Basic $token\r\n');
  }
  request.write('\r\n');
  return Uint8List.fromList(ascii.encode(request.toString()));
}

/// Validates an HTTP proxy `CONNECT` response header block (without the trailing `\r\n\r\n`).
///
/// Throws [WebSocketConnectException] with a `null` [WebSocketConnectException.status] on any
/// malformed response or non-200 proxy status so an untrusted proxy cannot forge an origin
/// OT-SES-005 refusal.
void parseProxyConnectResponse(List<int> head) {
  final text = latin1.decode(head);
  final lines = text.split('\r\n');
  if (lines.isEmpty ||
      (!lines.first.startsWith('HTTP/1.1 ') &&
          !lines.first.startsWith('HTTP/1.0 '))) {
    throw const WebSocketConnectException(
      'the HTTP proxy CONNECT response has an invalid status line',
    );
  }
  final statusLine = lines.first;
  if (statusLine.length < 12 ||
      (statusLine.length > 12 && statusLine[12] != ' ')) {
    throw const WebSocketConnectException(
      'the HTTP proxy CONNECT response has an invalid status code',
    );
  }
  final status = int.tryParse(statusLine.substring(9, 12));
  if (status == null || status < 100 || status > 999) {
    throw const WebSocketConnectException(
      'the HTTP proxy CONNECT response has an invalid status code',
    );
  }
  for (var i = 1; i < lines.length; i++) {
    final colon = lines[i].indexOf(':');
    if (colon <= 0) {
      throw const WebSocketConnectException(
        'the HTTP proxy CONNECT response has a malformed header line',
      );
    }
  }
  if (status != 200) {
    throw WebSocketConnectException(
      'the HTTP proxy refused CONNECT with status $status',
    );
  }
}

Future<(RawSocket, StreamSubscription<RawSocketEvent>)> _connectProxyTunnel(
  Uri targetUrl,
  String proxyHost,
  int proxyPort,
  String? proxyCredentials,
  _Attempt attempt,
) async {
  final task = await RawSocket.startConnect(proxyHost, proxyPort);
  attempt.trackRawConnect(task);
  final RawSocket rawSocket;
  try {
    rawSocket = await task.socket;
  } finally {
    attempt.trackRawConnect(null);
  }
  attempt.trackNativeRawSocket(rawSocket);
  if (attempt.abandoned) {
    attempt.trackNativeRawSocket(null);
    await rawSocket.close();
    throw WebSocketConnectException('the upgrade timed out: $targetUrl');
  }

  final requestBytes = buildProxyConnectRequest(
    targetUrl,
    credentials: proxyCredentials,
  );
  var writeOffset = 0;
  final headBytes = <int>[];
  final connected = Completer<void>();
  late final StreamSubscription<RawSocketEvent> sub;

  void fail(Object error) {
    if (!connected.isCompleted) {
      connected.completeError(error);
    }
  }

  void writeRequest() {
    try {
      while (writeOffset < requestBytes.length) {
        final written = rawSocket.write(requestBytes, writeOffset);
        if (written == 0) {
          rawSocket.writeEventsEnabled = true;
          return;
        }
        writeOffset += written;
      }
      rawSocket.writeEventsEnabled = false;
    } on IOException catch (e) {
      fail(WebSocketConnectException('the HTTP proxy exchange failed: $e'));
    } on StateError catch (e) {
      fail(
        WebSocketConnectException(
          'the HTTP proxy exchange failed: ${e.message}',
        ),
      );
    }
  }

  void readResponse() {
    try {
      while (!connected.isCompleted) {
        final byte = rawSocket.read(1);
        if (byte == null || byte.isEmpty) {
          return;
        }
        headBytes.add(byte[0]);
        if (headBytes.length > _maxHttpHeaderBytes) {
          fail(
            const WebSocketConnectException(
              'the HTTP proxy CONNECT response exceeded the header size limit',
            ),
          );
          return;
        }
        final len = headBytes.length;
        if (len >= 4 &&
            headBytes[len - 4] == 0x0D &&
            headBytes[len - 3] == 0x0A &&
            headBytes[len - 2] == 0x0D &&
            headBytes[len - 1] == 0x0A) {
          rawSocket.readEventsEnabled = false;
          parseProxyConnectResponse(headBytes.sublist(0, len - 4));
          connected.complete();
          return;
        }
      }
    } on WebSocketConnectException catch (e) {
      fail(e);
    } on IOException catch (e) {
      fail(WebSocketConnectException('the HTTP proxy exchange failed: $e'));
    } on StateError catch (e) {
      fail(
        WebSocketConnectException(
          'the HTTP proxy exchange failed: ${e.message}',
        ),
      );
    }
  }

  sub = rawSocket.listen(
    (event) {
      switch (event) {
        case RawSocketEvent.write:
          if (writeOffset < requestBytes.length) {
            writeRequest();
          } else {
            rawSocket.writeEventsEnabled = false;
          }
        case RawSocketEvent.read:
          readResponse();
        case RawSocketEvent.readClosed:
        case RawSocketEvent.closed:
          fail(
            const WebSocketConnectException(
              'the HTTP proxy closed the connection before answering CONNECT',
            ),
          );
      }
    },
    onError: (Object error) {
      fail(WebSocketConnectException('the HTTP proxy exchange failed: $error'));
    },
    onDone: () {
      fail(
        const WebSocketConnectException(
          'the HTTP proxy closed the connection before answering CONNECT',
        ),
      );
    },
    cancelOnError: true,
  );

  writeRequest();
  try {
    await connected.future;
    if (attempt.abandoned) {
      throw WebSocketConnectException('the upgrade timed out: $targetUrl');
    }
    return (rawSocket, sub);
  } on Object {
    attempt.trackNativeRawSocket(null);
    unawaited(sub.cancel());
    unawaited(rawSocket.close().then<void>((_) {}, onError: (Object _) {}));
    rethrow;
  }
}

/// Establishes the first reachable raw TCP transport across [hops] (in order), failing over only
/// on pre-TLS TCP connect or proxy `CONNECT` failures and never after timeout or TLS errors.
Future<(RawSocket, StreamSubscription<RawSocketEvent>?, ProxyHop?)>
_connectFirstReachableHop(
  Uri url,
  List<ProxyHop?> hops,
  _Attempt attempt,
) async {
  for (var i = 0; i < hops.length; i++) {
    if (attempt.abandoned) {
      throw WebSocketConnectException('the upgrade timed out: $url');
    }
    final hop = hops[i];
    try {
      if (hop != null) {
        final (rawSocket, sub) = await _connectProxyTunnel(
          url,
          hop.host,
          hop.port,
          hop.credentials,
          attempt,
        );
        return (rawSocket, sub, hop);
      }
      final targetPort = resolveWssPort(url);
      final task = await RawSocket.startConnect(url.host, targetPort);
      attempt.trackRawConnect(task);
      final RawSocket rawSocket;
      try {
        rawSocket = await task.socket;
      } finally {
        attempt.trackRawConnect(null);
      }
      attempt.trackNativeRawSocket(rawSocket);
      if (attempt.abandoned) {
        attempt.trackNativeRawSocket(null);
        await rawSocket.close();
        throw WebSocketConnectException('the upgrade timed out: $url');
      }
      return (rawSocket, null, null);
    } on WebSocketConnectException {
      if (attempt.abandoned || i + 1 >= hops.length) {
        rethrow;
      }
    } on IOException {
      if (attempt.abandoned || i + 1 >= hops.length) {
        rethrow;
      }
    }
  }
  throw WebSocketConnectException('the connection failed: $url');
}

Future<(RawSecureSocket, RawSocket, ProxyHop?)> _connectRawTls(
  Uri url,
  List<String> alpnProtocols,
  _Attempt attempt, {
  required List<Uint8List> serverCertificateHashes,
  required List<ProxyHop?> hops,
}) async {
  final (rawSocket, subscription, winningHop) = await _connectFirstReachableHop(
    url,
    hops,
    attempt,
  );
  final RawSecureSocket socket;
  try {
    socket = await RawSecureSocket.secure(
      rawSocket,
      subscription: subscription,
      host: url.host,
      supportedProtocols: alpnProtocols,
      onBadCertificate: serverCertificateHashes.isEmpty
          ? null
          : (cert) => _matchesAnyHash(cert.der, serverCertificateHashes),
    );
  } on Object {
    attempt.trackNativeRawSocket(null);
    unawaited(rawSocket.close().then<void>((_) {}, onError: (Object _) {}));
    rethrow;
  }
  // Retain both rawSocket and rawSecureSocket on attempt so abandon() can force-close rawSocket
  // if a silent peer stalls TLS close_notify.
  attempt.trackRawSecureSocket(socket);
  if (attempt.abandoned) {
    attempt
      ..trackRawSecureSocket(null)
      ..trackNativeRawSocket(null);
    unawaited(socket.close().then<void>((_) {}, onError: (Object _) {}));
    unawaited(rawSocket.close().then<void>((_) {}, onError: (Object _) {}));
    throw WebSocketConnectException('the upgrade timed out: $url');
  }
  if (serverCertificateHashes.isNotEmpty) {
    try {
      verifyPeerCertificatePins(
        () => socket.peerCertificate,
        serverCertificateHashes,
      );
    } on Object {
      attempt
        ..trackRawSecureSocket(null)
        ..trackNativeRawSocket(null);
      unawaited(socket.close().then<void>((_) {}, onError: (Object _) {}));
      unawaited(rawSocket.close().then<void>((_) {}, onError: (Object _) {}));
      rethrow;
    }
  }
  return (socket, rawSocket, winningHop);
}

Future<(ByteChannel, String?)> _openWss(
  Uri url,
  List<String> protocols,
  Random random,
  _Attempt attempt, {
  required List<Uint8List> serverCertificateHashes,
}) async {
  // Honor environment HTTP proxy configuration over an owned RawSocket CONNECT tunnel so stalled
  // origin TLS handshakes still close the OS socket on timeout.
  final proxyDirective = HttpClient.findProxyFromEnvironment(
    url.replace(scheme: 'https'),
  );
  final hops = parseProxyDirectives(proxyDirective);
  final (socket, rawSocket, winningHop) = await _connectRawTls(
    url,
    const ['h2', 'http/1.1'],
    attempt,
    serverCertificateHashes: serverCertificateHashes,
    hops: hops,
  );
  if (socket.selectedProtocol == 'h2') {
    final transport = RawSecureSocketHttp2Transport(socket, rawSocket);
    final (ByteChannel, String?)? result;
    try {
      result = await Http2WebSocket.connectTransport(
        transport: transport,
        url: url,
        protocols: protocols,
      );
    } finally {
      attempt
        ..trackRawSecureSocket(null)
        ..trackNativeRawSocket(null);
    }
    if (result != null) {
      if (attempt.abandoned) {
        result.$1.destroy();
        throw WebSocketConnectException('the upgrade timed out: $url');
      }
      return result;
    }
    // Peer negotiated h2 without SETTINGS_ENABLE_CONNECT_PROTOCOL = 1; close and fall back to HTTP/1.1.
    transport.destroy();
  } else {
    // Peer did not negotiate h2 ALPN; close and fall back to HTTP/1.1 over RawSocket-owned TLS.
    attempt
      ..trackRawSecureSocket(null)
      ..trackNativeRawSocket(null);
    unawaited(socket.close().then<void>((_) {}, onError: (Object _) {}));
    unawaited(rawSocket.close().then<void>((_) {}, onError: (Object _) {}));
  }
  if (attempt.abandoned) {
    throw WebSocketConnectException('the upgrade timed out: $url');
  }
  return _openWssHttp1Fallback(
    url,
    protocols,
    random,
    attempt,
    serverCertificateHashes: serverCertificateHashes,
    proxy: winningHop,
  );
}

/// Runs an HTTP/1.1 WebSocket upgrade over [transport] and returns the active [ByteChannel] and
/// negotiated protocol.
///
/// Maps transport [IOException] and [StateError] (for example, a socket closed right after TLS
/// before the request flushes) to [WebSocketConnectException] and destroys the channel on failure.
Future<(ByteChannel, String?)> upgradeHttp1Transport({
  required Http2Transport transport,
  required Uri url,
  required List<String> protocols,
  required Random random,
}) async {
  final channel = RawTransportChannel(transport);
  var handoff = false;
  try {
    final key = base64.encode([
      for (var i = 0; i < 16; i++) random.nextInt(256),
    ]);
    final host = url.host.contains(':') ? '[${url.host}]' : url.host;
    final port = resolveWssPort(url);
    final authority = url.hasPort && url.port != 443 ? '$host:$port' : host;
    final path = url.path.isEmpty ? '/' : url.path;
    final request =
        'GET $path HTTP/1.1\r\n'
        'Host: $authority\r\n'
        'Connection: Upgrade\r\n'
        'Upgrade: websocket\r\n'
        'Sec-WebSocket-Version: 13\r\n'
        'Sec-WebSocket-Key: $key\r\n'
        'Sec-WebSocket-Protocol: ${protocols.join(', ')}\r\n'
        '\r\n';
    try {
      transport.add(Uint8List.fromList(ascii.encode(request)));
      await transport.flush();
    } on IOException catch (e) {
      throw WebSocketConnectException('the HTTP exchange failed: $e');
    } on StateError catch (e) {
      throw WebSocketConnectException('the HTTP exchange failed: ${e.message}');
    }

    final (status, headers) = await channel.responseHead;
    final protocol = WebSocketUpgrade.judge(
      status: status,
      header: (name) => headers[name],
      key: key,
    );
    handoff = true;
    return (channel, protocol);
  } finally {
    if (!handoff) {
      channel.destroy();
    }
  }
}

/// Direct or proxied `wss://` HTTP/1.1 fallback over a [RawSocket]-owned TLS connection so mid-TLS
/// timeouts close the underlying OS socket immediately without leaking.
Future<(ByteChannel, String?)> _openWssHttp1Fallback(
  Uri url,
  List<String> protocols,
  Random random,
  _Attempt attempt, {
  required List<Uint8List> serverCertificateHashes,
  required ProxyHop? proxy,
}) async {
  final (socket, rawSocket, _) = await _connectRawTls(
    url,
    const ['http/1.1'],
    attempt,
    serverCertificateHashes: serverCertificateHashes,
    hops: [proxy],
  );
  final transport = RawSecureSocketHttp2Transport(socket, rawSocket);
  var handoff = false;
  try {
    final (channel, protocol) = await upgradeHttp1Transport(
      transport: transport,
      url: url,
      protocols: protocols,
      random: random,
    );
    attempt
      ..trackRawSecureSocket(null)
      ..trackNativeRawSocket(null);
    if (attempt.abandoned) {
      channel.destroy();
      throw WebSocketConnectException('the upgrade timed out: $url');
    }
    handoff = true;
    return (channel, protocol);
  } finally {
    if (!handoff) {
      attempt
        ..trackRawSecureSocket(null)
        ..trackNativeRawSocket(null);
    }
  }
}

int _findHeaderEnd(List<int> bytes) {
  for (var i = 0; i <= bytes.length - 4; i++) {
    if (bytes[i] == 0x0D &&
        bytes[i + 1] == 0x0A &&
        bytes[i + 2] == 0x0D &&
        bytes[i + 3] == 0x0A) {
      return i;
    }
  }
  return -1;
}

(int, Map<String, List<String>>) _parseHttp1ResponseHead(List<int> head) {
  final text = latin1.decode(head);
  final lines = text.split('\r\n');
  if (lines.isEmpty || !lines.first.startsWith('HTTP/1.1 ')) {
    throw const WebSocketConnectException(
      'the HTTP/1.1 upgrade response has an invalid status line',
    );
  }
  final statusLine = lines.first;
  if (statusLine.length < 12 ||
      (statusLine.length > 12 && statusLine[12] != ' ')) {
    throw const WebSocketConnectException(
      'the HTTP/1.1 upgrade response has an invalid status code',
    );
  }
  final status = int.tryParse(statusLine.substring(9, 12));
  if (status == null || status < 100 || status > 999) {
    throw const WebSocketConnectException(
      'the HTTP/1.1 upgrade response has an invalid status code',
    );
  }
  final headers = <String, List<String>>{};
  for (var i = 1; i < lines.length; i++) {
    final line = lines[i];
    final colon = line.indexOf(':');
    if (colon <= 0) {
      throw const WebSocketConnectException(
        'the HTTP/1.1 upgrade response has a malformed header line',
      );
    }
    final name = line.substring(0, colon).toLowerCase();
    final value = line.substring(colon + 1).trim();
    (headers[name] ??= []).add(value);
  }
  return (status, headers);
}

/// Adapts an [Http2Transport] for an HTTP/1.1 WebSocket upgrade: parses the HTTP/1.1 response head
/// and then forwards the upgraded byte stream as a [ByteChannel].
final class RawTransportChannel implements ByteChannel {
  /// Wraps [_transport], immediately observing both its input stream and its `done` future so
  /// asynchronous transport errors never escape to the zone.
  RawTransportChannel(this._transport) {
    _head.future.ignore();
    _sub = _transport.input.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
    unawaited(_transport.done.then<void>((_) {}, onError: _onError));
  }

  final Http2Transport _transport;
  final StreamController<Uint8List> _input = StreamController<Uint8List>();
  final Completer<(int, Map<String, List<String>>)> _head =
      Completer<(int, Map<String, List<String>>)>();
  final List<int> _headBytes = [];
  late final StreamSubscription<Uint8List> _sub;
  bool _upgraded = false;

  /// The parsed HTTP/1.1 status code and lower-cased response headers.
  Future<(int, Map<String, List<String>>)> get responseHead => _head.future;

  void _onData(Uint8List chunk) {
    if (_upgraded) {
      if (!_input.isClosed) {
        _input.add(chunk);
      }
      return;
    }
    _headBytes.addAll(chunk);
    if (_headBytes.length > _maxHttpHeaderBytes) {
      _headBytes.clear();
      if (!_head.isCompleted) {
        _head.completeError(
          const WebSocketConnectException(
            'the HTTP/1.1 upgrade response exceeded the header size limit',
          ),
        );
      }
      destroy();
      return;
    }
    final end = _findHeaderEnd(_headBytes);
    if (end < 0) {
      return;
    }
    _upgraded = true;
    try {
      final parsed = _parseHttp1ResponseHead(_headBytes.sublist(0, end));
      final leftoverStart = end + 4;
      final leftover = leftoverStart < _headBytes.length
          ? Uint8List.fromList(_headBytes.sublist(leftoverStart))
          : null;
      _headBytes.clear();
      if (!_head.isCompleted) {
        _head.complete(parsed);
      }
      if (leftover != null && !_input.isClosed) {
        _input.add(leftover);
      }
    } on WebSocketConnectException catch (e) {
      _headBytes.clear();
      if (!_head.isCompleted) {
        _head.completeError(e);
      }
      destroy();
    }
  }

  void _onError(Object error, StackTrace stackTrace) {
    if (!_head.isCompleted) {
      _head.completeError(
        WebSocketConnectException('the HTTP exchange failed: $error'),
      );
    }
    if (!_input.isClosed) {
      if (_upgraded || _input.hasListener) {
        _input.addError(error, stackTrace);
      }
      unawaited(_input.close());
    }
  }

  void _onDone() {
    if (!_head.isCompleted) {
      _head.completeError(
        const WebSocketConnectException(
          'the HTTP/1.1 upgrade ended before a response',
        ),
      );
    }
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
  }

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  void add(Uint8List bytes) => _transport.add(bytes);

  @override
  Future<void> flush() => _transport.flush();

  @override
  void destroy() {
    unawaited(_sub.cancel());
    _transport.destroy();
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
  }
}

Future<(ByteChannel, String?)> _openHttp1(
  Uri url,
  List<String> protocols,
  Random random,
  _Attempt attempt,
) async {
  final key = base64.encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
  final client = HttpClient()..userAgent = null;
  attempt.trackClient(client);
  client.connectionFactory = (uri, proxyHost, proxyPort) async {
    if (proxyHost != null) {
      return Socket.startConnect(proxyHost, proxyPort!);
    }
    final task = await Socket.startConnect(uri.host, uri.port);
    attempt.trackConnect(task);
    unawaited(
      task.socket.then<void>(
        (s) {
          attempt
            ..trackConnect(null)
            ..trackRawSocket(s);
        },
        onError: (Object _) {
          attempt.trackConnect(null);
        },
      ),
    );
    return task;
  };
  var upgraded = false;
  try {
    final response = await _request(client, url, key, protocols);
    final protocol = WebSocketUpgrade.judge(
      status: response.statusCode,
      header: (name) => response.headers[name],
      key: key,
    );
    final socket = await response.detachSocket();
    attempt.trackRawSocket(null);
    if (attempt.abandoned) {
      socket.destroy();
      throw WebSocketConnectException('the upgrade timed out: $url');
    }
    upgraded = true;
    return (_SocketChannel(socket), protocol);
  } finally {
    attempt.trackClient(null);
    if (!upgraded) {
      attempt.trackRawSocket(null);
    }
    // After a 101 the socket is detached and no longer the client's; on any failure the client's
    // connections are ended at once.
    client.close(force: !upgraded);
  }
}

bool _matchesAnyHash(Uint8List der, List<Uint8List> expected) {
  final actual = sha256.convert(der).bytes;
  var matched = false;
  for (final hash in expected) {
    if (hash.length != actual.length) {
      continue;
    }
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ hash[i];
    }
    if (diff == 0) {
      matched = true;
    }
  }
  return matched;
}

Future<HttpClientResponse> _request(
  HttpClient client,
  Uri url,
  String key,
  List<String> protocols,
) async {
  final request = await client.openUrl('GET', url.replace(scheme: 'http'));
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
final class IoWebSocketPort implements WebSocketPort, WriteTrackablePort {
  /// A port over a byte channel; the random source makes the masks, and `clock` times the 2 s close
  /// bound (OT-SES-942) and the 30 s frame write bound (OT-SES-943).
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
      StreamController<WebSocketEvent>(sync: true);
  final Completer<void> _ended = Completer<void>();
  Future<void> _tail = Future<void>.value();
  SessionTimer? _activeWriteTimer;
  void Function()? _onWriteTaken;
  void Function(bool started)? _onIncompleteMessage;
  Uint8List? _pongPayload;
  bool _inIncompleteMessage = false;
  bool _ponging = false;
  bool _closeSent = false;
  bool _closeReceived = false;
  bool _answeringClose = false;
  bool _destroyed = false;

  @override
  bool get observesControlFrames => true;

  @override
  bool get hasWriteInFlight => _activeWriteTimer != null;

  @override
  bool get isClosingOrClosed =>
      _closeSent || _destroyed || _ended.isCompleted || _events.isClosed;

  @override
  bool get hasIncompleteMessage => _reader.hasIncompleteMessage;

  @override
  set onWriteTaken(void Function()? callback) => _onWriteTaken = callback;

  @override
  set onIncompleteMessage(void Function(bool started)? callback) =>
      _onIncompleteMessage = callback;

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  Future<void> send(Uint8List message) async {
    if (_closeSent || _destroyed || _ended.isCompleted) {
      throw const WebSocketSendFailed('the connection is closed');
    }
    await _write(Rfc6455Writer.binary(message, _mask()));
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
        wroteClose = await _writeClose(
          Rfc6455Writer.close(code, reason, _mask()),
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
    _activeWriteTimer?.cancel();
    _activeWriteTimer = null;
    _channel.destroy();
  }

  /// Aborts the transport with no close frame and reports the session closed `overloaded` (OT-SES-943).
  void _abortOverloaded() {
    _finish(
      code: webSocketCloseCode(SessionCloseCode.overloaded),
      reason: SessionCloseCode.overloaded.reason,
    );
    _destroy();
  }

  Uint8List _mask() =>
      Uint8List.fromList([for (var i = 0; i < 4; i++) _random.nextInt(256)]);

  /// Writes in call order; each caller gets the outcome of its own write.
  ///
  /// Once the connection is destroyed, or once a close has started for any frame other than the
  /// close frame itself, a queued write is abandoned without reaching the transport (OT-SES-942).
  /// Non-close frames (binary and pong) are bounded by [_writeBound] from write start (OT-SES-943).
  Future<void> _write(Uint8List bytes, {bool isClose = false}) {
    final next = _tail.then((_) {
      if (_destroyed || (!isClose && _closeSent)) {
        if (isClose) {
          throw StateError('the connection is closed');
        }
        throw const WebSocketSendFailed('the connection is closed');
      }
      if (isClose) {
        _channel.add(bytes);
        return _channel.flush();
      }
      return _writeFrame(bytes);
    });
    // The chain only orders the writes. A failed write fails its own caller through `next`.
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Writes one non-close frame (binary or pong) bounded by [_writeBound] from write start
  /// (OT-SES-943). Arms the timer before touching the channel so a throwing clock leaves nothing
  /// written and surfaces the defect. Maps transport [IOException] and [StateError] to
  /// [WebSocketSendFailed].
  Future<void> _writeFrame(Uint8List bytes) {
    final done = Completer<void>();
    final SessionTimer timer;
    try {
      timer = _clock.schedule(_writeBound, () {
        if (!done.isCompleted) {
          _activeWriteTimer = null;
          if (_closeSent) {
            _destroy();
            _finish();
          } else {
            _abortOverloaded();
          }
          done.completeError(
            const WebSocketSendFailed('the peer did not take the frame'),
          );
        }
      });
    } on Object {
      _destroy();
      _finish();
      rethrow;
    }
    _activeWriteTimer = timer;
    void clearTimer() {
      timer.cancel();
      if (identical(_activeWriteTimer, timer)) {
        _activeWriteTimer = null;
      }
    }

    final Future<void> flush;
    try {
      _channel.add(bytes);
      flush = _channel.flush();
    } on IOException {
      clearTimer();
      _destroy();
      _finish();
      return Future<void>.error(
        const WebSocketSendFailed('the transport failed under the write'),
      );
    } on StateError {
      clearTimer();
      _destroy();
      _finish();
      return Future<void>.error(
        const WebSocketSendFailed('the connection is closed'),
      );
    } on Object {
      clearTimer();
      _destroy();
      _finish();
      rethrow;
    }
    flush.then<void>(
      (_) {
        clearTimer();
        if (!done.isCompleted) {
          if (_destroyed) {
            done.completeError(
              const WebSocketSendFailed('the connection is closed'),
            );
          } else {
            done.complete();
            if (!isClosingOrClosed) {
              _onWriteTaken?.call();
            }
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        clearTimer();
        if (!done.isCompleted) {
          _destroy();
          _finish();
          if (error is IOException) {
            done.completeError(
              const WebSocketSendFailed('the transport failed under the write'),
              stackTrace,
            );
          } else if (error is StateError) {
            done.completeError(
              const WebSocketSendFailed('the connection is closed'),
              stackTrace,
            );
          } else {
            done.completeError(error, stackTrace);
          }
        }
      },
    );
    return done.future;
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

  /// Writes a close frame within [_closeBound] (OT-SES-942). Returns true only when the write
  /// finished within the bound; a close the peer does not take within 2 s ends the connection.
  Future<bool> _writeClose(Uint8List bytes) async {
    final Future<bool> bounded;
    try {
      bounded = _withinCloseBound(_write(bytes, isClose: true));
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
    var failed = true;
    try {
      while (!_closeSent && !_destroyed && !_ended.isCompleted) {
        final payload = _pongPayload;
        if (payload == null) {
          break;
        }
        _pongPayload = null;
        try {
          await _write(Rfc6455Writer.pong(payload, _mask()));
        } on WebSocketSendFailed {
          break;
        }
      }
      failed = false;
    } finally {
      _ponging = false;
      if (failed) {
        _destroy();
        _finish();
      }
    }
  }

  void _onData(Uint8List chunk) {
    (int?, String)? pendingClose;
    var messageCompleted = false;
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
        case WebSocketBinary():
          messageCompleted = true;
        case WebSocketText() ||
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
    final incomplete = _reader.hasIncompleteMessage;
    if (!incomplete) {
      if (_inIncompleteMessage) {
        _inIncompleteMessage = false;
        _onIncompleteMessage?.call(false);
      }
    } else if (!_inIncompleteMessage || messageCompleted) {
      _inIncompleteMessage = true;
      _onIncompleteMessage?.call(true);
    }
    if (pendingClose != null) {
      _answeringClose = true;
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
        await _writeClose(
          Rfc6455Writer.close(
            sendable ? code : null,
            sendable ? reason : '',
            _mask(),
          ),
        );
      }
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
    if (_answeringClose) {
      // Let the pending close echo finish within its 2 s bound before destroying the channel.
      return;
    }
    _destroy();
    _finish();
  }

  void _emit(WebSocketEvent event) {
    if (!_events.isClosed) {
      _events.add(event);
    }
  }

  /// Ends the connection once. When no close frame was read, the end is a close with [code] and
  /// [reason] (no status code by default, OT-SES-242).
  void _finish({int? code, String reason = ''}) {
    if (_ended.isCompleted) {
      return;
    }
    _ended.complete();
    unawaited(_subscription.cancel());
    if (!_events.isClosed) {
      _events
        ..add(WebSocketClosed(code, reason))
        ..close();
    }
  }
}
