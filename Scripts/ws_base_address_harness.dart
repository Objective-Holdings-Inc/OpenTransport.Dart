// Injected-base-address test harness for `packages/open_transport_websocket` (Section G, issue 17).
//
// Starts three minimal RFC 6455 WebSocket hosts bound on loopback port 0 and injects their bound
// `ws://` URIs into the `dart test` child process via environment variables, so no file under
// `packages/` contains a loopback or default-host literal:
//   - OT_WS_TEST_HOST_A        (/alpha-ws, reply marker 0xA1)
//   - OT_WS_TEST_HOST_B        (/beta-ws, reply marker 0xB2)
//   - OT_WS_TEST_BROWSER_HOST  (/page-injected-ws, reply marker 0x5A)
//
// Usage:
//   dart Scripts/ws_base_address_harness.dart                 # runs `dart test -x live` (VM gate)
//   dart Scripts/ws_base_address_harness.dart --browser       # runs browser_connect_test on dart2wasm
//   dart Scripts/ws_base_address_harness.dart -- <test args>  # runs `dart test <test args>`
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

/// Environment variable carrying Host A's bound `ws://` URI (`/alpha-ws`).
const String wsTestHostAEnv = 'OT_WS_TEST_HOST_A';

/// Environment variable carrying Host B's bound `ws://` URI (`/beta-ws`).
const String wsTestHostBEnv = 'OT_WS_TEST_HOST_B';

/// Environment variable carrying the browser test host's bound `ws://` URI (`/page-injected-ws`).
const String wsTestBrowserHostEnv = 'OT_WS_TEST_BROWSER_HOST';

/// Parses CLI arguments for the harness into the `dart` subcommand arguments to execute inside
/// `packages/open_transport_websocket`.
List<String> parseHarnessArgs(List<String> args) {
  if (args.isEmpty) {
    return const ['test', '-x', 'live'];
  }
  if (args.length == 1 && args.first == '--browser') {
    return const [
      'test',
      '-p',
      'chrome',
      '--compiler',
      'dart2wasm',
      'test/browser_connect_test.dart',
    ];
  }
  if (args.first == '--') {
    if (args.length == 1) {
      throw const FormatException('missing dart test arguments after --');
    }
    return ['test', ...args.sublist(1)];
  }
  throw FormatException('unrecognized arguments: ${args.join(' ')}');
}

/// A minimal RFC 6455 WebSocket test host bound on loopback port 0.
///
/// Serves WebSocket upgrades on any path (recording the upgrade path, offered subprotocols, and
/// `Origin` header, and replying to every binary message with stream 0 + one `MESSAGE` frame
/// carrying `[tag]`), plus non-upgrade HTTP control endpoints:
/// - `GET /__observations`: JSON `{"paths": [...], "protocols": [...], "origins": [...]}`
/// - `POST /__reset`: clears recorded observations (`204 No Content`)
final class InjectedWsHost {
  InjectedWsHost._(this._server, this.url, this.tag);

  final HttpServer _server;

  /// The bound `ws://` URI (host, OS-assigned port, and mount path).
  final Uri url;

  /// Distinct marker byte this host puts in its reply payload.
  final int tag;

  /// Upgrade paths observed by this host since startup or the last `/__reset`.
  final List<String> paths = [];

  /// `Sec-WebSocket-Protocol` values offered by clients since startup or the last `/__reset`.
  final List<String> offeredProtocols = [];

  /// `Origin` headers observed on upgrades since startup or the last `/__reset`.
  final List<String?> origins = [];

  final Set<WebSocket> _sockets = {};
  late final Future<void> _serving;

  /// Binds a new host on loopback port 0 and starts accepting connections.
  static Future<InjectedWsHost> start({
    required String mountPath,
    required int tag,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final url = Uri(
      scheme: 'ws',
      host: server.address.address,
      port: server.port,
      path: mountPath,
    );
    final host = InjectedWsHost._(server, url, tag);
    host._serving = host._serve();
    return host;
  }

  static const List<String> _singleValueHeaders = [
    'upgrade',
    'sec-websocket-version',
    'sec-websocket-key',
    'sec-websocket-extensions',
    'origin',
  ];

  static final RegExp _windowBitsValue = RegExp(r'^(?:[89]|1[0-5])$');
  static final RegExp _zeroPaddedInt = RegExp(r'^0\d+$');

  /// Validates RFC 6455 / RFC 7692 `Sec-WebSocket-Extensions` syntax before passing the request to
  /// `WebSocketTransformer.upgrade`, which otherwise throws `ArgumentError` (for example on
  /// zero-padded integers like `server_max_window_bits=08`) or `HttpException` on malformed input.
  static bool _isValidWebSocketExtensions(String raw) {
    final parts = raw.split(',');
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) {
        return false;
      }
      final HeaderValue parsed;
      try {
        parsed = HeaderValue.parse(trimmed);
      } on HttpException {
        return false;
      } on FormatException {
        return false;
      } on ArgumentError {
        return false;
      }
      if (parsed.value.isEmpty) {
        return false;
      }
      for (final entry in parsed.parameters.entries) {
        final name = entry.key.toLowerCase();
        final value = entry.value;
        if (name == 'server_max_window_bits') {
          if (value == null || !_windowBitsValue.hasMatch(value)) {
            return false;
          }
        } else if (name == 'client_max_window_bits') {
          if (value != null && !_windowBitsValue.hasMatch(value)) {
            return false;
          }
        } else if (value != null && _zeroPaddedInt.hasMatch(value)) {
          return false;
        }
      }
    }
    return true;
  }

  Future<void> _serve() async {
    await for (final request in _server) {
      if (_singleValueHeaders.any(
        (name) => (request.headers[name]?.length ?? 0) > 1,
      )) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        continue;
      }
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        await _handleControl(request);
        continue;
      }
      final extHeaders = request.headers['sec-websocket-extensions'];
      if (extHeaders != null &&
          extHeaders.isNotEmpty &&
          !_isValidWebSocketExtensions(extHeaders.single)) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        continue;
      }
      final originHeaders = request.headers['origin'];
      paths.add(request.uri.path);
      origins.add(
        originHeaders == null || originHeaders.isEmpty
            ? null
            : originHeaders.single,
      );
      final offered = request.headers['sec-websocket-protocol'] ?? const [];
      offeredProtocols.addAll(offered);
      try {
        final socket = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: (protocols) =>
              protocols.isEmpty ? null : protocols.first,
        );
        _sockets.add(socket);
        unawaited(_handleSocket(socket));
      } on SocketException catch (error) {
        stderr.writeln('ws_base_address_harness: upgrade failed: $error');
      } on WebSocketException catch (error) {
        stderr.writeln('ws_base_address_harness: upgrade failed: $error');
      } on HttpException catch (error) {
        stderr.writeln('ws_base_address_harness: upgrade failed: $error');
        try {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
        } on StateError {
          // Response already detached or committed.
        } on SocketException {
          // Client socket already closed.
        } on HttpException {
          // Response already closed or invalid.
        }
      }
    }
  }

  Future<void> _handleControl(HttpRequest request) async {
    final response = request.response;
    if (request.method == 'GET' && request.uri.path == '/__observations') {
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'paths': paths,
          'protocols': offeredProtocols,
          'origins': origins,
        }),
      );
      await response.close();
      return;
    }
    if (request.method == 'POST' && request.uri.path == '/__reset') {
      paths.clear();
      offeredProtocols.clear();
      origins.clear();
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }
    response.statusCode = HttpStatus.notFound;
    await response.close();
  }

  Future<void> _handleSocket(WebSocket socket) async {
    try {
      await for (final message in socket) {
        if (message is List<int>) {
          // Stream 0 (varint 0x00) + one MESSAGE frame whose payload is [tag].
          final reply = FrameBytes.encode(
            SessionFrame(FrameType.message, Uint8List.fromList([tag])),
          );
          socket.add(Uint8List.fromList([0x00, ...reply]));
        }
      }
    } finally {
      _sockets.remove(socket);
    }
  }

  /// Stops accepting connections, closes open sockets, and releases the listening port.
  Future<void> stop() async {
    final open = List<WebSocket>.of(_sockets);
    for (final socket in open) {
      try {
        await socket.close();
      } on SocketException {
        // Already closed.
      } on WebSocketException {
        // Already closed.
      }
    }
    await _server.close(force: true);
    await _serving;
  }
}

/// Locates the workspace root containing `packages/open_transport_websocket/pubspec.yaml`.
Directory findWorkspaceRoot() {
  final sep = Platform.pathSeparator;
  final candidates = [
    Directory.current.absolute,
    if (Platform.script.isScheme('file'))
      File.fromUri(Platform.script).parent.parent.absolute,
  ];
  for (var directory in candidates) {
    while (true) {
      final marker = File(
        '${directory.path}${sep}packages${sep}open_transport_websocket${sep}pubspec.yaml',
      );
      if (marker.existsSync()) {
        return directory;
      }
      final parent = directory.parent;
      if (parent.path == directory.path) {
        break;
      }
      directory = parent;
    }
  }
  throw StateError(
    'workspace root (containing packages/open_transport_websocket/pubspec.yaml) was not found',
  );
}

Future<void> main(List<String> args) async {
  final List<String> dartArgs;
  try {
    dartArgs = parseHarnessArgs(args);
  } on FormatException catch (error) {
    stderr
      ..writeln('ws_base_address_harness: ${error.message}')
      ..writeln(
        'usage: dart Scripts/ws_base_address_harness.dart [--browser | -- <dart test args>]',
      );
    exitCode = 64;
    return;
  }

  final root = findWorkspaceRoot();
  final sep = Platform.pathSeparator;
  final packageDir = '${root.path}${sep}packages${sep}open_transport_websocket';

  final hosts = <InjectedWsHost>[];
  final subscriptions = <StreamSubscription<ProcessSignal>>[];
  try {
    final hostA = await InjectedWsHost.start(mountPath: '/alpha-ws', tag: 0xA1);
    hosts.add(hostA);
    final hostB = await InjectedWsHost.start(mountPath: '/beta-ws', tag: 0xB2);
    hosts.add(hostB);
    final browserHost = await InjectedWsHost.start(
      mountPath: '/page-injected-ws',
      tag: 0x5A,
    );
    hosts.add(browserHost);

    final child = await Process.start(
      Platform.resolvedExecutable,
      dartArgs,
      workingDirectory: packageDir,
      environment: {
        ...Platform.environment,
        wsTestHostAEnv: hostA.url.toString(),
        wsTestHostBEnv: hostB.url.toString(),
        wsTestBrowserHostEnv: browserHost.url.toString(),
      },
      mode: ProcessStartMode.inheritStdio,
    );
    // Watch SIGINT without forwarding it: a terminal delivers SIGINT to the whole foreground
    // process group, so forwarding a second SIGINT makes `package:test` exit immediately and skip
    // `tearDownAll`. Keep forwarding SIGTERM and SIGHUP on non-Windows hosts.
    subscriptions.add(ProcessSignal.sigint.watch().listen((_) {}));
    if (!Platform.isWindows) {
      subscriptions
        ..add(ProcessSignal.sigterm.watch().listen(child.kill))
        ..add(ProcessSignal.sighup.watch().listen(child.kill));
    }
    exitCode = await child.exitCode;
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    await Future.wait(hosts.map((host) => host.stop()));
  }
}
