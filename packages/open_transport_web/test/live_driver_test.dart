// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm')
@Tags(['live', 'chrome'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Idle Notes --serve, then `dart test -p chrome` with injected OT_BASE_ADDRESS.
///
/// Notes allows Origin `https://app.example` only. Chrome dart tests originate
/// from the test server and cannot set Origin, so the CONNECT is 403. This
/// driver skips and names that unless OT_BROWSER_LIVE=1 is set to force the
/// attempt (a host that allows the page origin can pass).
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
      final chrome = _chrome();
      if (chrome == null) {
        fail('Chrome is not on PATH. $_gate');
      }

      final process = await Process.start('dotnet', [host, '--serve']);
      final errors = StringBuffer();
      final stderr = process.stderr
          .transform(utf8.decoder)
          .listen(errors.write);
      final lines = _Lines(process.stdout);
      try {
        final urlLine = await _next(lines, errors);
        expect(urlLine.startsWith('url='), isTrue, reason: '$urlLine\n$errors');
        final url = urlLine.substring(4);
        final hashLine = await _next(lines, errors);
        expect(
          hashLine.startsWith('sha256='),
          isTrue,
          reason: '$hashLine\n$errors',
        );
        final hash = hashLine.substring(7);
        expect(await _next(lines, errors), 'ready', reason: '$errors');

        final result = await Process.run(
          'dart',
          [
            'test',
            '-p',
            'chrome',
            '--compiler',
            'dart2wasm',
            '--dart-define=OT_BASE_ADDRESS=$url',
            '--dart-define=OT_CERT_SHA256=$hash',
            'test/live_chrome_test.dart',
          ],
          environment: {'CHROME_EXECUTABLE': chrome},
        );
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}\n$errors',
        );
      } finally {
        await lines.close();
        await stderr.cancel();
        try {
          await process.stdin.close();
        } on StateError {
          // The pipe is already closed.
        }
        try {
          await process.exitCode.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          process.kill();
          await process.exitCode;
        }
      }
    },
    skip: _skipped(),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

const _gate =
    'OT_BROWSER_LIVE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> '
    'dart test test/live_driver_test.dart';

String? _skipped() {
  if (Platform.environment['OT_BROWSER_LIVE'] == '1') {
    return null;
  }
  return 'Set $_gate. Notes Origin is https://app.example; Chrome dart tests '
      'cannot send it, so the CONNECT 403s unless the host allows the page '
      'origin. This test does not build the host.';
}

String? _chrome() {
  final named = Platform.environment['CHROME_EXECUTABLE'];
  if (named != null && named.isNotEmpty && File(named).existsSync()) {
    return named;
  }
  for (final candidate in const [
    '/usr/bin/google-chrome',
    '/usr/bin/google-chrome-stable',
    '/opt/google/chrome/chrome',
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
  ]) {
    if (File(candidate).existsSync()) {
      return candidate;
    }
  }
  return null;
}

Future<String> _next(_Lines lines, StringBuffer errors) async {
  try {
    return await lines.next().timeout(const Duration(seconds: 20));
  } on TimeoutException {
    fail('the host wrote no line\n$errors');
  }
}

final class _Lines {
  _Lines(Stream<List<int>> source) {
    _subscription = source
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final waiter = _waiters.isEmpty ? null : _waiters.removeAt(0);
          if (waiter == null) {
            _pending.add(line);
          } else {
            waiter.complete(line);
          }
        }, onDone: _end);
  }

  final List<String> _pending = [];
  final List<Completer<String>> _waiters = [];
  late final StreamSubscription<String> _subscription;
  var _done = false;

  Future<String> next() {
    if (_pending.isNotEmpty) {
      return Future<String>.value(_pending.removeAt(0));
    }
    if (_done) {
      return Future<String>.error(StateError('the host closed stdout'));
    }
    final waiter = Completer<String>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void _end() {
    _done = true;
    for (final waiter in _waiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('the host closed stdout'));
      }
    }
    _waiters.clear();
  }

  Future<void> close() => _subscription.cancel();
}
