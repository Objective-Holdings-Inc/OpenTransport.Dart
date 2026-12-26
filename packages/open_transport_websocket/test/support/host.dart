import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

/// The command that runs the loopback tests.
const String loopbackGate =
    'OPENTRANSPORT_NET=<checkout of OpenTransport.NET> dart test test/loopback_test.dart';

/// Why the loopback tests skip, or null when `OPENTRANSPORT_NET` is set.
String? loopbackSkip() {
  final net = Platform.environment['OPENTRANSPORT_NET'];
  if (net == null || net.isEmpty) {
    return 'Set $loopbackGate. The test builds test/host against that checkout.';
  }
  return null;
}

Future<String>? _built;

/// Builds `test/host` once per test run into `.dart_tool/websocket_host` and returns its dll path.
Future<String> buildLoopbackHost() => _build();

/// Builds test/host once per test run into the package's git-ignored `.dart_tool`, and returns the
/// path of its dll. A missing `dotnet` or checkout, or a failed build, fails the test.
Future<String> _build() => _built ??= () async {
  final net = Platform.environment['OPENTRANSPORT_NET']!;
  if (!File(
    '$net/src/OpenTransport.Session.WebSocket/OpenTransport.Session.WebSocket.csproj',
  ).existsSync()) {
    fail(
      'OPENTRANSPORT_NET is not a checkout of OpenTransport.NET. $loopbackGate',
    );
  }
  final output = '${Directory.current.path}/.dart_tool/websocket_host';
  final ProcessResult result;
  try {
    result = await Process.run('dotnet', [
      'build',
      'test/host',
      '-c',
      'Release',
      '-o',
      output,
      '-nologo',
    ]);
  } on ProcessException {
    fail('dotnet is not on PATH. $loopbackGate');
  }
  if (result.exitCode != 0) {
    fail(
      'the loopback host did not build:\n${result.stdout}\n${result.stderr}',
    );
  }
  return '$output/WebSocketHost.dll';
}();

/// One OpenTransport.NET WebSocket host process on loopback port 0.
final class LoopbackHost {
  LoopbackHost._(
    this._process,
    this._lines,
    this._errors,
    this._stderr,
    this.url,
    this.certSha256,
    this.proxyAuthority,
    this.closedAuthority,
  );

  final Process _process;
  final _Lines _lines;
  final StringBuffer _errors;
  final StreamSubscription<String> _stderr;

  /// The `ws` or `wss` URL of `/desk-ws` the host reported for the port it was bound to.
  final Uri url;

  /// The 32-byte SHA-256 hash of the host's loopback TLS certificate when started with `http2Only`,
  /// or null for plaintext HTTP/1.1.
  final Uint8List? certSha256;

  /// The `host:port` authority of the host's HTTP `CONNECT` proxy when started in a proxy mode, or
  /// null otherwise.
  final String? proxyAuthority;

  /// A `host:port` authority whose TCP listener was closed before `ready`, for proxy failover
  /// tests, or null when not provided by the mode.
  final String? closedAuthority;

  /// Starts a host that keeps at most [maxSessions] sessions and pings every [pingSeconds].
  ///
  /// With [allowAnonymous] the host opens a session whose `AUTHENTICATE` token is null (OT-SES-226).
  /// [refreshValidationSeconds] is its `refreshValidationDeadline` (OT-SES-261).
  /// With [http2Only], Kestrel serves HTTPS + HTTP/2 only (HTTP/1.1 disabled).
  static Future<LoopbackHost> start({
    required int maxSessions,
    required int pingSeconds,
    bool allowAnonymous = false,
    int refreshValidationSeconds = 10,
    bool http2Only = false,
    String? mode,
  }) async {
    final dll = await _build();
    final effectiveMode = mode ?? (http2Only ? 'http2' : null);
    final process = await Process.start('dotnet', [
      dll,
      '$maxSessions',
      '$pingSeconds',
      '$allowAnonymous',
      '$refreshValidationSeconds',
      ?effectiveMode,
    ]);
    final errors = StringBuffer();
    final stderr = process.stderr.transform(utf8.decoder).listen(errors.write);
    final lines = _Lines(process.stdout);
    try {
      final urlLine = await _next(lines, errors);
      if (!urlLine.startsWith('url=')) {
        fail('the host wrote $urlLine\n$errors');
      }
      Uint8List? certHash;
      String? proxyAuthority;
      String? closedAuthority;
      var nextLine = await _next(lines, errors);
      while (nextLine != 'ready') {
        if (nextLine.startsWith('cert=')) {
          certHash = _decodeHex(nextLine.substring(5));
        } else if (nextLine.startsWith('proxy=')) {
          proxyAuthority = nextLine.substring(6);
        } else if (nextLine.startsWith('closed=')) {
          closedAuthority = nextLine.substring(7);
        } else {
          break;
        }
        nextLine = await _next(lines, errors);
      }
      expect(nextLine, 'ready', reason: '$errors');
      return LoopbackHost._(
        process,
        lines,
        errors,
        stderr,
        Uri.parse(urlLine.substring(4)),
        certHash,
        proxyAuthority,
        closedAuthority,
      );
    } on Object {
      // A host that never became ready (a wrong line, or the 30 s wait ran out) is a process this
      // test started: it is stopped before the failure is reported.
      process.kill();
      await stderr.cancel();
      await process.exitCode;
      rethrow;
    }
  }

  static Uint8List _decodeHex(String hex) => Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);

  /// The next line the host wrote: `closed <name>` when a session ends.
  Future<String> nextLine() => _next(_lines, _errors);

  /// Writes one control line to the host's stdin.
  void sendLine(String line) => _process.stdin.writeln(line);

  /// Closes the host's stdin, which stops it, and waits for it to exit. A host that does not exit
  /// within 10 s is killed: it is a process this test started.
  Future<void> stop() async {
    try {
      await _process.stdin.close();
    } on StateError {
      // The pipe is already closed.
    }
    try {
      final code = await _process.exitCode.timeout(const Duration(seconds: 10));
      expect(code, 0, reason: '$_errors');
    } on TimeoutException {
      _process.kill();
      await _process.exitCode;
      fail('the host did not stop when its stdin closed\n$_errors');
    } finally {
      await _lines.close();
      await _stderr.cancel();
    }
  }
}

Future<String> _next(_Lines lines, StringBuffer errors) async {
  try {
    return await lines.next().timeout(const Duration(seconds: 30));
  } on TimeoutException {
    fail('the host wrote no line\n$errors');
  }
}

/// Stdout lines of the host, read in order by one reader.
final class _Lines {
  _Lines(Stream<List<int>> source) {
    _subscription = source
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_line, onDone: _end);
  }

  final List<String> _pending = [];
  final List<Completer<String>> _waiters = [];
  late final StreamSubscription<String> _subscription;
  bool _done = false;

  void _line(String line) {
    if (_waiters.isEmpty) {
      _pending.add(line);
    } else {
      _waiters.removeAt(0).complete(line);
    }
  }

  void _end() {
    _done = true;
    for (final waiter in _waiters) {
      waiter.completeError(StateError('the host closed its stdout'));
    }
    _waiters.clear();
  }

  Future<String> next() {
    if (_pending.isNotEmpty) {
      return Future.value(_pending.removeAt(0));
    }
    if (_done) {
      return Future.error(StateError('the host closed its stdout'));
    }
    final waiter = Completer<String>();
    _waiters.add(waiter);
    return waiter.future;
  }

  Future<void> close() => _subscription.cancel();
}
