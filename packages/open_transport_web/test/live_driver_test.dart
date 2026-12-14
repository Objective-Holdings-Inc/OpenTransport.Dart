@TestOn('vm')
@Tags(['live', 'chrome'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'live_host.dart' show BoundedPipeCapture, driverPipeMaxBytes;

/// `dart test -p chrome --compiler dart2wasm test/live_chrome_test.dart`, with the gate and the Notes dll in the environment.
///
/// The page starts the Notes host itself, from the VM side (`live_host.dart`, `spawnHybridUri`), because only the page knows
/// its own origin, which the host has to allow (`--allow-origin`, exact origins only). This driver checks the gate and
/// the tools, runs the Chrome test with the JSON reporter, and fails unless exactly that one test ran and passed: a
/// skipped run is no live run. Chrome is found by `package:test` (`CHROME_EXECUTABLE`, or `google-chrome` on the path).
void main() {
  test(
    'chrome live against Notes --serve',
    () async {
      final host = Platform.environment['OT_NOTES_HOST'];
      if (host == null || host.isEmpty || !File(host).existsSync()) {
        fail('OT_NOTES_HOST must be the Notes dll. $_gate');
      }
      try {
        final version = await Process.run('dotnet', ['--version']);
        if (version.exitCode != 0) {
          fail('dotnet --version exited ${version.exitCode}. $_gate');
        }
      } on ProcessException {
        fail('dotnet is not on PATH. $_gate');
      }
      final inner = await Process.start(Platform.resolvedExecutable, [
        'test',
        '-p',
        'chrome',
        '--compiler',
        'dart2wasm',
        '--reporter',
        'json',
        'test/live_chrome_test.dart',
      ]);
      var exited = false;
      unawaited(inner.exitCode.then((_) => exited = true));
      addTearDown(() async {
        // The inner run is ours: it does not outlive this test, whatever ended it.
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

const _gate =
    'OT_BROWSER_LIVE=1 OT_NOTES_HOST=<dir>/OpenTransport.Samples.Notes.dll '
    'dart test test/live_driver_test.dart';

String? _skipped() {
  if (Platform.environment['OT_BROWSER_LIVE'] == '1') {
    return null;
  }
  return 'Set $_gate. This test does not build the host.';
}
