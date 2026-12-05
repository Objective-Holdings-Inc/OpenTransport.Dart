import 'websocket_port.dart';

/// A platform with neither `dart:io` nor a browser has no WebSocket to open.
Future<(WebSocketPort, String?)> openWebSocket(
  Uri url,
  List<String> protocols,
  Duration timeout,
) {
  throw UnsupportedError(
    'connectWebSocketSession requires dart:io ($url, ${protocols.length} protocols, $timeout)',
  );
}
