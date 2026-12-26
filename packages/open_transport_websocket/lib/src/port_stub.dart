import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'websocket_port.dart';

/// A platform with neither `dart:io` nor JS interop has no WebSocket to open.
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout, {
  SessionClock clock = const SystemSessionClock(),
  List<Uint8List> serverCertificateHashes = const [],
}) {
  throw UnsupportedError(
    'connectWebSocketSession requires dart:io or a browser ($url, ${protocols.length} protocols, $timeout, ${serverCertificateHashes.length} hashes)',
  );
}
