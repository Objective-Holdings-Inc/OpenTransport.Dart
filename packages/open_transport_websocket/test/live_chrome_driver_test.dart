@TestOn('vm')
@Tags(['live', 'chrome'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/host.dart' show buildLoopbackHost;
import 'support/live_browser_ws_host.dart'
    show BoundedPipeCapture, driverPipeMaxBytes;

const _gate =
    'OT_BROWSER_LIVE=1 OPENTRANSPORT_NET=<checkout of OpenTransport.NET> '
    'dart test test/live_chrome_driver_test.dart';

String? _skipped() {
  if (Platform.environment['OT_BROWSER_LIVE'] == '1') {
    final net = Platform.environment['OPENTRANSPORT_NET'];
    if (net == null || net.isEmpty) {
      return 'Set $_gate.';
    }
    return null;
  }
  return 'Set $_gate.';
}

/// Runs `test/live_chrome_test.dart` in Chrome under `dart2wasm` against the built
/// `MapOpenTransportWebSocket` host (`WebSocketHost.dll`), failing unless exactly one test ran,
/// passed, and was not skipped.
void main() {
  test(
    'chrome live against MapOpenTransportWebSocket',
    () async {
      final dll = await buildLoopbackHost();
      try {
        final version = await Process.run('dotnet', ['--version']);
        if (version.exitCode != 0) {
          fail('dotnet --version exited ${version.exitCode}. $_gate');
        }
      } on ProcessException {
        fail('dotnet is not on PATH. $_gate');
      }
      final inner = await Process.start(
        Platform.resolvedExecutable,
        [
          'test',
          '-p',
          'chrome',
          '--compiler',
          'dart2wasm',
          '--reporter',
          'json',
          'test/live_chrome_test.dart',
        ],
        environment: {'OT_WS_HOST': dll},
      );
      var exited = false;
      unawaited(inner.exitCode.then((_) => exited = true));
      addTearDown(() async {
        if (!exited) {
          inner.kill(ProcessSignal.sigkill);
          await inner.exitCode;
        }
      });
      void killInner() {
        if (!exited) {
          inner.kill(ProcessSignal.sigkill);
        }
      }

      final stdoutCapture = BoundedPipeCapture(
        name: 'child stdout',
        maxBytes: driverPipeMaxBytes,
        onOverflow: killInner,
      )..drain(inner.stdout);
      final stderrCapture = BoundedPipeCapture(
        name: 'child stderr',
        maxBytes: driverPipeMaxBytes,
        onOverflow: killInner,
      )..drain(inner.stderr);
      final code = await inner.exitCode;
      await Future.wait([stdoutCapture.done, stderrCapture.done]);
      final output = stdoutCapture.text;
      final errors = stderrCapture.text;
      final overflow =
          stdoutCapture.overflowError ?? stderrCapture.overflowError;
      if (overflow != null) {
        fail(
          'live Chrome test runner output overflow: $overflow\n$output\n$errors',
        );
      }
      final events = [
        for (final line in const LineSplitter().convert(output))
          if (line.startsWith('{')) jsonDecode(line) as Map<String, Object?>,
      ];
      final results = [
        for (final event in events)
          if (event['type'] == 'testDone' && event['hidden'] != true) event,
      ];
      final done = [
        for (final event in events)
          if (event['type'] == 'done') event,
      ];
      final reason = '$output\n$errors';
      expect(code, 0, reason: reason);
      expect(results, hasLength(1), reason: reason);
      expect(results.single['result'], 'success', reason: reason);
      expect(
        results.single['skipped'],
        false,
        reason: 'the live test skipped, which is no live run:\n$reason',
      );
      expect(done.single['success'], true, reason: reason);
    },
    skip: _skipped(),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
