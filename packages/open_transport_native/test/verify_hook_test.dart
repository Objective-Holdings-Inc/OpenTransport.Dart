@TestOn('vm')
library;

import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:test/test.dart';

import '../tool/verify_hook.dart' as verifier;

const String _assetId = 'package:open_transport_native/src/native/ot_ffi.dart';

String get _hostTriple {
  if (Platform.isLinux) {
    return Platform.version.contains('_arm64')
        ? 'aarch64-unknown-linux-gnu'
        : 'x86_64-unknown-linux-gnu';
  }
  if (Platform.isMacOS) {
    return Platform.version.contains('_arm64')
        ? 'aarch64-apple-darwin'
        : 'x86_64-apple-darwin';
  }
  if (Platform.isWindows) {
    return Platform.version.contains('_arm64')
        ? 'aarch64-pc-windows-msvc'
        : 'x86_64-pc-windows-msvc';
  }
  throw UnsupportedError('unsupported OS ${Platform.operatingSystem}');
}

String get _hostTargetName {
  final arch = Platform.version.contains('_arm64') ? 'arm64' : 'x64';
  if (Platform.isLinux) return 'linux-$arch';
  if (Platform.isMacOS) return 'macos-$arch';
  if (Platform.isWindows) return 'windows-$arch';
  throw UnsupportedError('unsupported OS ${Platform.operatingSystem}');
}

String get _hostDynExt {
  if (Platform.isMacOS) return '.dylib';
  if (Platform.isWindows) return '.dll';
  return '.so';
}

/// Runs `tool/verify_hook.dart` inside a temporary package fixture whose
/// `hook/build.dart` executes [hookBody].
Future<ProcessResult> _runVerifierWithFakeHook({
  required Directory fixtureRoot,
  required String verifyScriptPath,
  required String hookBody,
  Map<String, String>? extraEnvironment,
  List<String> args = const [],
}) async {
  final hookDir = Directory.fromUri(fixtureRoot.uri.resolve('hook/'))
    ..createSync(recursive: true);
  File.fromUri(hookDir.uri.resolve('build.dart')).writeAsStringSync(hookBody);

  final env = <String, String>{...Platform.environment, ...?extraEnvironment};
  return Process.run(
    Platform.resolvedExecutable,
    [verifyScriptPath, ...args],
    workingDirectory: fixtureRoot.path,
    environment: env,
  );
}

void main() {
  late Directory scratchRoot;
  late String verifyScriptPath;

  setUp(() {
    final packageRoot = Directory.current.absolute;
    verifyScriptPath = File.fromUri(
      packageRoot.uri.resolve('tool/verify_hook.dart'),
    ).path;
    final parent = Directory.fromUri(
      packageRoot.uri.resolve('.dart_tool/verify_hook_tests/'),
    )..createSync(recursive: true);
    scratchRoot = parent.createTempSync('case-');
  });

  tearDown(() {
    if (scratchRoot.existsSync()) {
      scratchRoot.deleteSync(recursive: true);
    }
  });

  test(
    'S1: secrets are excluded from hook env and redacted from failure output',
    () async {
      const ghToken = 'ghp_TestSecretTokenValue12345';
      const cargoToken = 'cio_TestCargoRegistrySecret67890';
      const bannedTerms = 'secret-banned-pattern-value';
      const cargoExtra = 'secret-cargo-extra-header';
      const proxyPassword = 'proxy-secret-password-999';
      const proxyUrl = 'http://alice:$proxyPassword@proxy.example.test:0';

      final result = await _runVerifierWithFakeHook(
        fixtureRoot: scratchRoot,
        verifyScriptPath: verifyScriptPath,
        extraEnvironment: {
          'GH_TOKEN': ghToken,
          'CARGO_REGISTRY_TOKEN': cargoToken,
          'OT_BANNED_TERMS': bannedTerms,
          'CARGO_HTTP_EXTRA_HEADER': cargoExtra,
          'HTTPS_PROXY': proxyUrl,
        },
        args: [_hostTargetName],
        hookBody:
            '''
import 'dart:io';
void main(List<String> args) {
  for (final entry in Platform.environment.entries) {
    stderr.writeln('ENV:\${entry.key}=\${entry.value}');
  }
  stderr.writeln('CONFIG={"secret":"should-not-echo"}');
  stderr.writeln('proxy failure via $proxyUrl');
  exit(2);
}
''',
      );

      expect(result.exitCode, isNot(0));
      final combined = '${result.stdout}\n${result.stderr}';
      expect(combined, contains('hook exited 2'));
      expect(combined, contains('[redacted config/env line]'));
      expect(combined, contains('ENV:HTTPS_PROXY=[redacted]'));
      expect(combined, contains('proxy failure via [redacted]'));
      expect(combined, isNot(contains(ghToken)));
      expect(combined, isNot(contains(cargoToken)));
      expect(combined, isNot(contains(bannedTerms)));
      expect(combined, isNot(contains(cargoExtra)));
      expect(combined, isNot(contains(proxyPassword)));
      expect(combined, isNot(contains('GH_TOKEN=')));
      expect(combined, isNot(contains('CARGO_REGISTRY_TOKEN=')));
      expect(combined, isNot(contains('OT_BANNED_TERMS=')));
      expect(combined, isNot(contains('CARGO_HTTP_EXTRA_HEADER=')));
      expect(combined, isNot(contains('CONFIG=')));
    },
  );

  test(
    'S1: buildHookEnvironment excludes secrets and overrides CARGO_TARGET_DIR',
    () {
      final env = verifier.buildHookEnvironment({
        'PATH': '/usr/bin',
        'HOME': '/home/example',
        'CARGO_TARGET_DIR': '/tmp/untrusted',
        'GH_TOKEN': 'ghp_TestSecretTokenValue12345',
        'CARGO_REGISTRY_TOKEN': 'cio_TestCargoRegistrySecret67890',
        'OT_BANNED_TERMS': 'secret-banned-pattern-value',
        'CARGO_HTTP_EXTRA_HEADER': 'Authorization: Bearer secret',
      }, cargoTargetDir: '/staging/target');

      expect(env['PATH'], '/usr/bin');
      expect(env['HOME'], '/home/example');
      expect(env['CARGO_TARGET_DIR'], '/staging/target');
      expect(env.containsKey('GH_TOKEN'), isFalse);
      expect(env.containsKey('CARGO_REGISTRY_TOKEN'), isFalse);
      expect(env.containsKey('OT_BANNED_TERMS'), isFalse);
      expect(env.containsKey('CARGO_HTTP_EXTRA_HEADER'), isFalse);
    },
  );

  test('S1: sanitizeHookOutput drops [CONFIG] blocks, redacts proxy vars/userinfo, and handles truncation', () {
    const passwordWithSpecial = 'p/a?s#s';
    const passwordWithSpace = 'p q:r';
    const schemelessProxy = 'alice:pw@proxy.local:0';
    const spacePasswordProxy = 'alice:$passwordWithSpace@proxy.local:0';
    const rawUrlProxy = 'http://bob:$passwordWithSpecial@proxy.local:0';
    const credFreeProxy = 'socks5://plain-proxy.internal:0';
    const lowerProxy = 'http://carol:lowpw@lower.proxy:0';
    const output =
        '''
[INFO] Starting build
[CONFIG] RustBuilder: {
  "secret": "nested-config-value",
  "token": "nested-token"
}
[SEVERE] Build failed via $schemelessProxy, $spacePasswordProxy, and $rawUrlProxy
[SEVERE] Bare password $passwordWithSpecial and $passwordWithSpace leaked
[SEVERE] Plain proxy $credFreeProxy and lower $lowerProxy
[SEVERE] Mixed token alice:pw@proxy:0,https://host/
[WARNING] Retry failed
''';

    final sanitized = verifier.sanitizeHookOutput(
      output,
      parentEnvironment: const {
        'HTTPS_PROXY': schemelessProxy,
        'HTTP_PROXY': rawUrlProxy,
        'ALL_PROXY': credFreeProxy,
        'http_proxy': lowerProxy,
        'https_proxy': spacePasswordProxy,
        'all_proxy': 'socks5://all-lower.internal:0',
      },
    );

    expect(sanitized, contains('[INFO] Starting build'));
    expect(sanitized, contains('[redacted config/env line]'));
    expect(sanitized, isNot(contains('RustBuilder')));
    expect(sanitized, isNot(contains('nested-config-value')));
    expect(sanitized, isNot(contains('nested-token')));
    expect(sanitized, contains('[SEVERE] Build failed via '));
    expect(sanitized, contains('[WARNING] Retry failed'));
    expect(sanitized, isNot(contains(schemelessProxy)));
    expect(sanitized, isNot(contains('alice:pw')));
    expect(sanitized, isNot(contains('alice:p')));
    expect(sanitized, isNot(contains(spacePasswordProxy)));
    expect(sanitized, isNot(contains(passwordWithSpace)));
    expect(sanitized, isNot(contains('p q:r')));
    expect(sanitized, isNot(contains(rawUrlProxy)));
    expect(sanitized, isNot(contains(passwordWithSpecial)));
    expect(sanitized, isNot(contains(credFreeProxy)));
    expect(sanitized, isNot(contains(lowerProxy)));
    expect(sanitized, isNot(contains('lowpw')));
    expect(sanitized, contains('[redacted]@proxy:0,https://host/'));

    // Prove scheme-less fallthrough and prefix redaction independently of proxySecrets.
    expect(
      verifier.sanitizeHookOutput('dave:other@proxy:0,https://host/'),
      '[redacted]@proxy:0,https://host/',
    );
    expect(
      verifier.sanitizeHookOutput('a:b@proxy:0,https://u:pw@host/'),
      '[redacted]@proxy:0,https://[redacted]@host/',
    );

    final truncatedPartial = verifier.sanitizeHookOutput(
      'partial-password-suffix\n[SEVERE] actual error',
      truncated: true,
    );
    expect(truncatedPartial, isNot(contains('partial-password-suffix')));
    expect(truncatedPartial, contains('[SEVERE] actual error'));

    final truncatedSingleLine = verifier.sanitizeHookOutput(
      'only-one-huge-partial-line-with-secret',
      truncated: true,
    );
    expect(truncatedSingleLine, '[truncated]');
    expect(truncatedSingleLine, isNot(contains('secret')));
  });

  test('S2: inherited /tmp CARGO_TARGET_DIR is overridden with exact staging targetDir', () async {
    const fakeTmpTarget = '/tmp/ot-dart-should-ignore-target';
    final expectedTarget = Directory.fromUri(
      scratchRoot.uri.resolve('.dart_tool/verify_hook/target/'),
    ).path;

    final result = await _runVerifierWithFakeHook(
      fixtureRoot: scratchRoot,
      verifyScriptPath: verifyScriptPath,
      extraEnvironment: {'CARGO_TARGET_DIR': fakeTmpTarget},
      args: [_hostTargetName],
      hookBody:
          '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final targetDir = Platform.environment['CARGO_TARGET_DIR'] ?? '';
  if (targetDir != ${jsonEncode(expectedTarget)}) {
    stderr.writeln('RECEIVED_WRONG_TARGET=\$targetDir');
    exit(3);
  }
  final configArg = args.firstWhere((a) => a.startsWith('--config='));
  final input = jsonDecode(File(configArg.substring('--config='.length)).readAsStringSync()) as Map<String, Object?>;
  final outFile = File(input['out_file']! as String);
  final releaseDir = Directory('\$targetDir/$_hostTriple/release')..createSync(recursive: true);
  final lib = File('\${releaseDir.path}/libfake$_hostDynExt')..writeAsBytesSync([1, 2, 3, 4]);
  outFile.writeAsStringSync(jsonEncode({
    'status': 'success',
    'assets': [
      {
        'type': 'code_assets/code',
        'encoding': {'id': '$_assetId', 'file': lib.path},
      }
    ],
  }));
}
''',
    );

    expect(
      result.exitCode,
      0,
      reason: 'expected staging $expectedTarget, got: ${result.stderr}',
    );
  });

  test('S2: artifact in wrong target triple directory is refused', () async {
    final result = await _runVerifierWithFakeHook(
      fixtureRoot: scratchRoot,
      verifyScriptPath: verifyScriptPath,
      args: [_hostTargetName],
      hookBody:
          '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final targetDir = Platform.environment['CARGO_TARGET_DIR']!;
  final configArg = args.firstWhere((a) => a.startsWith('--config='));
  final input = jsonDecode(File(configArg.substring('--config='.length)).readAsStringSync()) as Map<String, Object?>;
  final outFile = File(input['out_file']! as String);
  Directory('\$targetDir/$_hostTriple/release').createSync(recursive: true);
  final wrongDir = Directory('\$targetDir/other-unknown-triple/release')..createSync(recursive: true);
  final lib = File('\${wrongDir.path}/libfake$_hostDynExt')..writeAsBytesSync([1, 2, 3, 4]);
  outFile.writeAsStringSync(jsonEncode({
    'status': 'success',
    'assets': [
      {
        'type': 'code_assets/code',
        'encoding': {'id': '$_assetId', 'file': lib.path},
      }
    ],
  }));
}
''',
    );

    expect(result.exitCode, isNot(0));
    expect(result.stderr.toString(), contains('outside expected directory'));
  });

  test('S2: artifact in release-evil prefix sibling is refused', () async {
    final result = await _runVerifierWithFakeHook(
      fixtureRoot: scratchRoot,
      verifyScriptPath: verifyScriptPath,
      args: [_hostTargetName],
      hookBody:
          '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final targetDir = Platform.environment['CARGO_TARGET_DIR']!;
  final configArg = args.firstWhere((a) => a.startsWith('--config='));
  final input = jsonDecode(File(configArg.substring('--config='.length)).readAsStringSync()) as Map<String, Object?>;
  final outFile = File(input['out_file']! as String);
  Directory('\$targetDir/$_hostTriple/release').createSync(recursive: true);
  final evilDir = Directory('\$targetDir/$_hostTriple/release-evil')..createSync(recursive: true);
  final lib = File('\${evilDir.path}/libfake$_hostDynExt')..writeAsBytesSync([1, 2, 3, 4]);
  outFile.writeAsStringSync(jsonEncode({
    'status': 'success',
    'assets': [
      {
        'type': 'code_assets/code',
        'encoding': {'id': '$_assetId', 'file': lib.path},
      }
    ],
  }));
}
''',
    );

    expect(result.exitCode, isNot(0));
    expect(result.stderr.toString(), contains('outside expected directory'));
  });

  test('S2: artifact outside staging directory is refused', () async {
    final outsideFile =
        File.fromUri(scratchRoot.uri.resolve('outside/libfake$_hostDynExt'))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync([1, 2, 3, 4]);

    final result = await _runVerifierWithFakeHook(
      fixtureRoot: scratchRoot,
      verifyScriptPath: verifyScriptPath,
      args: [_hostTargetName],
      hookBody:
          '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final targetDir = Platform.environment['CARGO_TARGET_DIR']!;
  final configArg = args.firstWhere((a) => a.startsWith('--config='));
  final input = jsonDecode(File(configArg.substring('--config='.length)).readAsStringSync()) as Map<String, Object?>;
  final outFile = File(input['out_file']! as String);
  Directory('\$targetDir/$_hostTriple/release').createSync(recursive: true);
  outFile.writeAsStringSync(jsonEncode({
    'status': 'success',
    'assets': [
      {
        'type': 'code_assets/code',
        'encoding': {'id': '$_assetId', 'file': ${jsonEncode(outsideFile.path)}},
      }
    ],
  }));
}
''',
    );

    expect(result.exitCode, isNot(0));
    expect(result.stderr.toString(), contains('outside expected directory'));
  });

  test('S2: symlinked triple directory is refused', () {
    final targetDir = Directory.fromUri(
      scratchRoot.uri.resolve('.dart_tool/verify_hook/target'),
    )..createSync(recursive: true);
    final outsideTriple = Directory.fromUri(
      scratchRoot.uri.resolve('outside-triple'),
    );
    Directory.fromUri(outsideTriple.uri.resolve('release/'))
        .createSync(recursive: true);
    final realLib = File.fromUri(
      outsideTriple.uri.resolve('release/libfake$_hostDynExt'),
    )..writeAsBytesSync([1, 2, 3, 4]);
    Link('${targetDir.path}/$_hostTriple').createSync(outsideTriple.path);

    final validation = verifier.validateEmittedArtifact(
      artifactPath:
          '${targetDir.path}/$_hostTriple/release/libfake$_hostDynExt',
      targetDir: targetDir,
      triple: _hostTriple,
      expectedExtension: _hostDynExt,
    );

    expect(validation.size, isNull);
    expect(validation.error, contains('outside expected directory'));
    expect(realLib.existsSync(), isTrue);
  });

  test('S2: symlinked release directory is refused', () {
    final targetDir = Directory.fromUri(
      scratchRoot.uri.resolve('.dart_tool/verify_hook/target'),
    )..createSync(recursive: true);
    final outsideRelease = Directory.fromUri(
      scratchRoot.uri.resolve('outside-release'),
    )..createSync(recursive: true);
    final realLib = File.fromUri(
      outsideRelease.uri.resolve('libfake$_hostDynExt'),
    )..writeAsBytesSync([1, 2, 3, 4]);
    Directory('${targetDir.path}/$_hostTriple').createSync(recursive: true);
    Link('${targetDir.path}/$_hostTriple/release')
        .createSync(outsideRelease.path);

    final validation = verifier.validateEmittedArtifact(
      artifactPath:
          '${targetDir.path}/$_hostTriple/release/libfake$_hostDynExt',
      targetDir: targetDir,
      triple: _hostTriple,
      expectedExtension: _hostDynExt,
    );

    expect(validation.size, isNull);
    expect(validation.error, contains('outside expected directory'));
    expect(realLib.existsSync(), isTrue);
  });

  test('S2: symlinked artifact inside staging directory is refused', () async {
    final result = await _runVerifierWithFakeHook(
      fixtureRoot: scratchRoot,
      verifyScriptPath: verifyScriptPath,
      args: [_hostTargetName],
      hookBody:
          '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final targetDir = Platform.environment['CARGO_TARGET_DIR']!;
  final configArg = args.firstWhere((a) => a.startsWith('--config='));
  final input = jsonDecode(File(configArg.substring('--config='.length)).readAsStringSync()) as Map<String, Object?>;
  final outFile = File(input['out_file']! as String);
  final releaseDir = Directory('\$targetDir/$_hostTriple/release')..createSync(recursive: true);
  final realFile = File('\${releaseDir.path}/libreal$_hostDynExt')..writeAsBytesSync([1, 2, 3, 4]);
  final link = Link('\${releaseDir.path}/libfake$_hostDynExt');
  if (link.existsSync()) link.deleteSync();
  link.createSync(realFile.path);
  outFile.writeAsStringSync(jsonEncode({
    'status': 'success',
    'assets': [
      {
        'type': 'code_assets/code',
        'encoding': {'id': '$_assetId', 'file': link.path},
      }
    ],
  }));
}
''',
    );

    expect(result.exitCode, isNot(0));
    expect(result.stderr.toString(), contains('must be a regular file'));
  });

  test('N2: large failure output is bounded to a tail', () async {
    final result = await _runVerifierWithFakeHook(
      fixtureRoot: scratchRoot,
      verifyScriptPath: verifyScriptPath,
      args: [_hostTargetName],
      hookBody: r'''
import 'dart:io';
void main(List<String> args) {
  stderr.writeln('HEAD_MARKER_DROPPED');
  final chunk = 'x' * 4096;
  for (var i = 0; i < 128; i++) {
    stderr.writeln(chunk);
  }
  stderr.writeln('TAIL_MARKER_KEPT');
  exit(4);
}
''',
    );

    expect(result.exitCode, isNot(0));
    final err = result.stderr.toString();
    expect(err, contains('TAIL_MARKER_KEPT'));
    expect(err, isNot(contains('HEAD_MARKER_DROPPED')));
    expect(err.length, lessThan(300 * 1024));
  });

  test(
    'N3: non-string encoding.file fails cleanly without uncaught TypeError',
    () async {
      final result = await _runVerifierWithFakeHook(
        fixtureRoot: scratchRoot,
        verifyScriptPath: verifyScriptPath,
        args: [_hostTargetName],
        hookBody:
            '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final configArg = args.firstWhere((a) => a.startsWith('--config='));
  final input = jsonDecode(File(configArg.substring('--config='.length)).readAsStringSync()) as Map<String, Object?>;
  final outFile = File(input['out_file']! as String);
  outFile.writeAsStringSync(jsonEncode({
    'status': 'success',
    'assets': [
      {
        'type': 'code_assets/code',
        'encoding': {'id': '$_assetId', 'file': 12345},
      }
    ],
  }));
}
''',
      );

      expect(result.exitCode, isNot(0));
      final err = result.stderr.toString();
      expect(err, contains('FAIL '));
      expect(err, isNot(contains('Unhandled exception')));
      expect(err, isNot(contains('TypeError')));
    },
  );

  test('N2: BoundedByteTail keeps only the last maxBytes bytes', () {
    final tail = verifier.BoundedByteTail(5)
      ..add(utf8.encode('abc'))
      ..add(utf8.encode('defgh'));
    expect(tail.truncated, isTrue);
    expect(tail.toUtf8String(), 'defgh');
  });

  test('N4: BoundedByteTail truncates a huge single line without newlines', () {
    final tail = verifier.BoundedByteTail(64);
    final singleLine = '${'A' * 1024}END_OF_LINE';
    tail.add(utf8.encode(singleLine));
    expect(tail.truncated, isTrue);
    final decoded = tail.toUtf8String();
    expect(decoded.length, 64);
    expect(decoded, endsWith('END_OF_LINE'));
    expect(decoded.contains('\n'), isFalse);
  });

  test('N2: runHookProcess kills child process that exceeds timeout', () async {
    final script = File.fromUri(scratchRoot.uri.resolve('hang.dart'))
      ..writeAsStringSync('''
import 'dart:async';
void main() {
  Timer(const Duration(minutes: 5), () {});
}
''');

    final result = await verifier.runHookProcess(
      Platform.resolvedExecutable,
      [script.path],
      workingDirectory: scratchRoot.path,
      environment: verifier.buildHookEnvironment(
        Platform.environment,
        cargoTargetDir: scratchRoot.path,
      ),
      timeout: const Duration(milliseconds: 300),
    );

    expect(result.timedOut, isTrue);
    expect(result.exitCode, isNot(0));
  });

  test('N2: runHookProcess kills descendant process tree on timeout', () async {
    final pidFile = File.fromUri(scratchRoot.uri.resolve('child.pid'));
    final parentScript = File.fromUri(scratchRoot.uri.resolve('parent.dart'))
      ..writeAsStringSync('''
import 'dart:async';
import 'dart:io';
void main(List<String> args) async {
  final child = await Process.start(
    Platform.resolvedExecutable,
    [args[0]],
  );
  File(args[1]).writeAsStringSync('\${child.pid}');
  Timer(const Duration(minutes: 5), () {});
}
''');
    final childScript = File.fromUri(scratchRoot.uri.resolve('child.dart'))
      ..writeAsStringSync('''
import 'dart:async';
void main() {
  Timer(const Duration(minutes: 5), () {});
}
''');

    final result = await verifier.runHookProcess(
      Platform.resolvedExecutable,
      [parentScript.path, childScript.path, pidFile.path],
      workingDirectory: scratchRoot.path,
      environment: verifier.buildHookEnvironment(
        Platform.environment,
        cargoTargetDir: scratchRoot.path,
      ),
      timeout: const Duration(milliseconds: 2500),
    );

    final childPid = pidFile.existsSync()
        ? int.tryParse(pidFile.readAsStringSync().trim())
        : null;
    var childVerifiedDead = false;
    try {
      expect(result.timedOut, isTrue);
      expect(result.exitCode, isNot(0));
      expect(
        pidFile.existsSync(),
        isTrue,
        reason: 'parent must write child.pid before timeout',
      );
      expect(childPid, isNotNull, reason: 'child.pid must contain a valid PID');
      final ps = Process.runSync('ps', ['-p', '$childPid', '-o', 'pid=']);
      final psOutput = ps.stdout.toString().trim();
      childVerifiedDead = psOutput.isEmpty;
      expect(psOutput, isEmpty, reason: 'descendant pid $childPid survived');
    } finally {
      if (!childVerifiedDead && childPid != null) {
        final psCheck = Process.runSync('ps', [
          '-p',
          '$childPid',
          '-o',
          'args=',
        ]);
        if (psCheck.stdout.toString().contains(childScript.path)) {
          Process.killPid(childPid, ProcessSignal.sigkill);
        }
      }
    }
  }, skip: Platform.isWindows ? 'POSIX ps check' : null);

  test('N2: runHookProcess enforces drain deadline when a descendant holds stdout open', () async {
    final pidFile = File.fromUri(scratchRoot.uri.resolve('pipe.pid'));
    final script = File.fromUri(scratchRoot.uri.resolve('pipe_holder.sh'))
      ..writeAsStringSync('''
#!/bin/sh
sleep 30 &
echo \$! > "\$1"
echo "parent-exiting"
exit 0
''');
    Process.runSync('chmod', ['+x', script.path]);

    final stopwatch = Stopwatch()..start();
    final result = await verifier.runHookProcess(
      script.path,
      [pidFile.path],
      workingDirectory: scratchRoot.path,
      environment: verifier.buildHookEnvironment(
        Platform.environment,
        cargoTargetDir: scratchRoot.path,
      ),
      timeout: const Duration(milliseconds: 600),
    );
    stopwatch.stop();

    final holderPid = pidFile.existsSync()
        ? int.tryParse(pidFile.readAsStringSync().trim())
        : null;
    try {
      expect(result.timedOut, isTrue);
      expect(result.exitCode, isNot(0));
      expect(result.cleanupWarning, contains('orphan descendant'));
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(pidFile.existsSync(), isTrue);
      expect(holderPid, isNotNull);
      // Because `process.exitCode` already completed, runHookProcess must not
      // signal the exited root PID or walk from it; the orphan holder survives
      // until this test cleans it up.
      final psBefore = Process.runSync('ps', [
        '-p',
        '$holderPid',
        '-o',
        'pid=',
      ]);
      expect(
        psBefore.stdout.toString().trim(),
        '$holderPid',
        reason: 'drain timeout must not signal exited root PID tree',
      );
    } finally {
      if (holderPid != null) {
        final psCheck = Process.runSync('ps', [
          '-p',
          '$holderPid',
          '-o',
          'args=',
        ]);
        if (psCheck.stdout.toString().contains('sleep 30')) {
          Process.killPid(holderPid, ProcessSignal.sigkill);
        }
      }
    }
  }, skip: Platform.isWindows ? 'POSIX shell script test' : null);

  test(
    'N3: hostTargetNameForAbi maps supported ABIs and refuses unknown ABIs',
    () {
      expect(verifier.hostTargetNameForAbi(Abi.linuxX64), 'linux-x64');
      expect(verifier.hostTargetNameForAbi(Abi.linuxArm64), 'linux-arm64');
      expect(verifier.hostTargetNameForAbi(Abi.macosX64), 'macos-x64');
      expect(verifier.hostTargetNameForAbi(Abi.macosArm64), 'macos-arm64');
      expect(verifier.hostTargetNameForAbi(Abi.windowsX64), 'windows-x64');
      expect(verifier.hostTargetNameForAbi(Abi.windowsArm64), 'windows-arm64');
      expect(
        () => verifier.hostTargetNameForAbi(Abi.androidArm),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => verifier.hostTargetNameForAbi(Abi.linuxRiscv64),
        throwsA(isA<UnsupportedError>()),
      );
    },
  );

  test('N3: extractAssetFile refuses non-string and empty file fields', () {
    final nonString = verifier.extractAssetFile({
      'status': 'success',
      'assets': [
        {
          'type': 'code_assets/code',
          'encoding': {'id': _assetId, 'file': 42},
        },
      ],
    });
    expect(nonString.file, isNull);
    expect(nonString.error, contains('not a non-empty string'));

    final empty = verifier.extractAssetFile({
      'status': 'success',
      'assets': [
        {
          'type': 'code_assets/code',
          'encoding': {'id': _assetId, 'file': ''},
        },
      ],
    });
    expect(empty.file, isNull);
    expect(empty.error, contains('not a non-empty string'));
  });

  test(
    'R5: parseLinuxProcStat decodes truncated multibyte UTF-8 comm as latin1',
    () {
      final procDir = Directory.fromUri(scratchRoot.uri.resolve('proc/'))
        ..createSync(recursive: true);
      final pidDir = Directory.fromUri(procDir.uri.resolve('1234/'))
        ..createSync(recursive: true);
      // Field 1: pid, Field 2: (comm with invalid/truncated UTF-8 bytes 0xE2 0x82),
      // followed by ASCII fields through field 22 (start time = 987654).
      final bytes = <int>[
        ...ascii.encode('1234 (bad'),
        0xE2,
        0x82,
        ...ascii.encode(
          ') S 42 1234 1234 0 -1 4194304 0 0 0 0 0 0 0 0 20 0 1 0 987654 0 0',
        ),
      ];
      File.fromUri(pidDir.uri.resolve('stat')).writeAsBytesSync(bytes);

      final parsed = verifier.parseLinuxProcStat(1234, procDir: procDir);
      expect(parsed.error, isNull);
      expect(parsed.stat, isNotNull);
      expect(parsed.stat!.ppid, 42);
      expect(parsed.stat!.startId, '987654');
    },
  );

  test('R5: collectDescendantIdentities reports stat parse errors in warning', () {
    final procDir = Directory.fromUri(scratchRoot.uri.resolve('proc_err/'))
      ..createSync(recursive: true);
    final rootDir = Directory.fromUri(procDir.uri.resolve('100/'))
      ..createSync(recursive: true);
    final badDir = Directory.fromUri(procDir.uri.resolve('200/'))
      ..createSync(recursive: true);
    File.fromUri(rootDir.uri.resolve('stat')).writeAsStringSync(
      '100 (root) S 1 100 100 0 -1 4194304 0 0 0 0 0 0 0 0 20 0 1 0 111111 0 0',
    );
    File.fromUri(badDir.uri.resolve('stat')).writeAsStringSync('malformed');

    final snapshot = verifier.collectDescendantIdentities(
      100,
      procDir: procDir,
    );
    expect(snapshot.rootStartId, '111111');
    expect(snapshot.warning, isNotNull);
    expect(snapshot.warning, startsWith('incomplete process-tree cleanup:'));
    expect(snapshot.warning, contains('malformed'));
  });
}
