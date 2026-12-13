// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  );

  final Process _process;
  final _Lines _lines;
  final StringBuffer _errors;
  final StreamSubscription<String> _stderr;

  /// The `ws` URL of `/desk-ws` the host reported for the port it was bound to.
  final Uri url;

  /// Starts a host that keeps at most [maxSessions] sessions and pings every [pingSeconds].
  ///
  /// With [allowAnonymous] the host opens a session whose `AUTHENTICATE` token is null (OT-SES-226).
  /// [refreshValidationSeconds] is its `refreshValidationDeadline` (OT-SES-261).
  static Future<LoopbackHost> start({
    required int maxSessions,
    required int pingSeconds,
    bool allowAnonymous = false,
    int refreshValidationSeconds = 10,
  }) async {
    final dll = await _build();
    final process = await Process.start('dotnet', [
      dll,
      '$maxSessions',
      '$pingSeconds',
      '$allowAnonymous',
      '$refreshValidationSeconds',
    ]);
    final errors = StringBuffer();
    final stderr = process.stderr.transform(utf8.decoder).listen(errors.write);
    final lines = _Lines(process.stdout);
    try {
      final urlLine = await _next(lines, errors);
      if (!urlLine.startsWith('url=')) {
        fail('the host wrote $urlLine\n$errors');
      }
      final host = LoopbackHost._(
        process,
        lines,
        errors,
        stderr,
        Uri.parse(urlLine.substring(4)),
      );
      expect(await host.nextLine(), 'ready', reason: '$errors');
      return host;
    } on Object {
      // A host that never became ready (a wrong line, or the 30 s wait ran out) is a process this
      // test started: it is stopped before the failure is reported.
      process.kill();
      await stderr.cancel();
      await process.exitCode;
      rethrow;
    }
  }

  /// The next line the host wrote: `closed <name>` when a session ends.
  Future<String> nextLine() => _next(_lines, _errors);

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
