/// Invokes `hook/build.dart` for one or more targets and fails unless each run
/// succeeds and emits an existing, non-empty regular native library inside the
/// staging target directory for
/// `package:open_transport_native/src/native/ot_ffi.dart`.
///
/// Build outputs live under `.dart_tool/verify_hook/` inside the package (never
/// `/tmp`). Run from `packages/open_transport_native`:
///
/// ```text
/// dart tool/verify_hook.dart
/// dart tool/verify_hook.dart --apple
/// dart tool/verify_hook.dart --link-mode=static ios-arm64 ios-arm64-sim ios-x64-sim
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

const String _packageName = 'open_transport_native';
const String _assetId = 'package:open_transport_native/src/native/ot_ffi.dart';

/// Default maximum number of trailing bytes retained per child output stream.
const int defaultMaxOutputBytes = 256 * 1024;

/// Default wall-clock deadline for a single `hook/build.dart` invocation.
const Duration defaultHookTimeout = Duration(minutes: 15);

const Set<String> _proxyEnvironmentKeys = {
  'HTTP_PROXY',
  'HTTPS_PROXY',
  'ALL_PROXY',
  'NO_PROXY',
  'http_proxy',
  'https_proxy',
  'all_proxy',
  'no_proxy',
};

const Set<String> _allowedEnvironmentKeys = {
  'PATH',
  'HOME',
  'USERPROFILE',
  'TMPDIR',
  'TMP',
  'TEMP',
  'USER',
  'LOGNAME',
  'LANG',
  'LC_ALL',
  'DEVELOPER_DIR',
  'SDKROOT',
  'CARGO_HOME',
  'RUSTUP_HOME',
  'RUSTUP_TOOLCHAIN',
  'ANDROID_NDK_HOME',
  'ANDROID_NDK_ROOT',
  'ANDROID_HOME',
  'ANDROID_SDK_ROOT',
  'SystemRoot',
  'SYSTEMROOT',
  'ComSpec',
  'COMSPEC',
  'WINDIR',
  'OS',
  'PROCESSOR_ARCHITECTURE',
  'ProgramFiles',
  'ProgramFiles(x86)',
  'LOCALAPPDATA',
  'APPDATA',
  'VCToolsInstallDir',
  'VSINSTALLDIR',
  'INCLUDE',
  'LIB',
  ..._proxyEnvironmentKeys,
};

final class _Target {
  const _Target({
    required this.name,
    required this.os,
    required this.arch,
    required this.triple,
    this.iosSdk,
  });

  final String name;
  final String os;
  final String arch;
  final String triple;
  final String? iosSdk;

  Map<String, Object?> codeAssetsConfig(String linkMode) => {
    'link_mode_preference': linkMode,
    'target_architecture': arch,
    'target_os': os,
    if (os == 'macos') 'macos': {'target_version': 12},
    if (os == 'ios') 'ios': {'target_sdk': iosSdk, 'target_version': 13},
  };

  String expectedExtension(String linkMode) {
    if (linkMode == 'static') {
      return os == 'windows' ? '.lib' : '.a';
    }
    return switch (os) {
      'macos' || 'ios' => '.dylib',
      'windows' => '.dll',
      _ => '.so',
    };
  }
}

const Map<String, _Target> _targets = {
  'linux-x64': _Target(
    name: 'linux-x64',
    os: 'linux',
    arch: 'x64',
    triple: 'x86_64-unknown-linux-gnu',
  ),
  'linux-arm64': _Target(
    name: 'linux-arm64',
    os: 'linux',
    arch: 'arm64',
    triple: 'aarch64-unknown-linux-gnu',
  ),
  'macos-arm64': _Target(
    name: 'macos-arm64',
    os: 'macos',
    arch: 'arm64',
    triple: 'aarch64-apple-darwin',
  ),
  'macos-x64': _Target(
    name: 'macos-x64',
    os: 'macos',
    arch: 'x64',
    triple: 'x86_64-apple-darwin',
  ),
  'ios-arm64': _Target(
    name: 'ios-arm64',
    os: 'ios',
    arch: 'arm64',
    triple: 'aarch64-apple-ios',
    iosSdk: 'iphoneos',
  ),
  'ios-arm64-sim': _Target(
    name: 'ios-arm64-sim',
    os: 'ios',
    arch: 'arm64',
    triple: 'aarch64-apple-ios-sim',
    iosSdk: 'iphonesimulator',
  ),
  'ios-x64-sim': _Target(
    name: 'ios-x64-sim',
    os: 'ios',
    arch: 'x64',
    triple: 'x86_64-apple-ios',
    iosSdk: 'iphonesimulator',
  ),
  'windows-x64': _Target(
    name: 'windows-x64',
    os: 'windows',
    arch: 'x64',
    triple: 'x86_64-pc-windows-msvc',
  ),
  'windows-arm64': _Target(
    name: 'windows-arm64',
    os: 'windows',
    arch: 'arm64',
    triple: 'aarch64-pc-windows-msvc',
  ),
};

const List<String> _appleTargets = [
  'macos-arm64',
  'macos-x64',
  'ios-arm64',
  'ios-arm64-sim',
  'ios-x64-sim',
];

/// Fixed-capacity buffer retaining only the last [maxBytes] bytes appended.
final class BoundedByteTail {
  /// Creates a buffer keeping at most [maxBytes] trailing bytes.
  BoundedByteTail(this.maxBytes) {
    if (maxBytes <= 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be positive');
    }
  }

  /// Maximum number of bytes retained.
  final int maxBytes;

  final List<int> _bytes = <int>[];
  bool _truncated = false;

  /// Whether earlier bytes were discarded to stay within [maxBytes].
  bool get truncated => _truncated;

  /// Appends [chunk], discarding oldest bytes if needed to respect [maxBytes].
  void add(List<int> chunk) {
    if (chunk.isEmpty) {
      return;
    }
    if (chunk.length >= maxBytes) {
      if (_bytes.isNotEmpty || chunk.length > maxBytes) {
        _truncated = true;
      }
      _bytes
        ..clear()
        ..addAll(chunk.sublist(chunk.length - maxBytes));
      return;
    }
    final overflow = _bytes.length + chunk.length - maxBytes;
    if (overflow > 0) {
      _truncated = true;
      _bytes.removeRange(0, overflow);
    }
    _bytes.addAll(chunk);
  }

  /// Decodes the retained tail bytes as UTF-8, tolerating split code units.
  String toUtf8String() => utf8.decode(_bytes, allowMalformed: true);
}

/// Result of running a child hook process with bounded output and a deadline.
final class HookProcessResult {
  /// Creates a process result snapshot.
  const HookProcessResult({
    required this.exitCode,
    required this.timedOut,
    required this.stdout,
    required this.stderr,
    required this.stdoutTruncated,
    required this.stderrTruncated,
    this.cleanupWarning,
  });

  /// Exit code reported by the child process, or non-zero on timeout.
  final int exitCode;

  /// Whether the child exceeded the configured deadline and was killed, or
  /// whether stream draining expired after normal child exit.
  final bool timedOut;

  /// Trailing UTF-8 text captured from stdout.
  final String stdout;

  /// Trailing UTF-8 text captured from stderr.
  final String stderr;

  /// Whether earlier stdout bytes were dropped.
  final bool stdoutTruncated;

  /// Whether earlier stderr bytes were dropped.
  final bool stderrTruncated;

  /// Warning emitted when process-tree cleanup could not be completed.
  final String? cleanupWarning;
}

/// Builds the minimal allow-listed environment for `hook/build.dart`.
///
/// Unconditionally sets `CARGO_TARGET_DIR` to [cargoTargetDir] and never copies
/// secret tokens or wildcard `CARGO_*` variables.
Map<String, String> buildHookEnvironment(
  Map<String, String> parentEnvironment, {
  required String cargoTargetDir,
}) {
  final environment = <String, String>{};
  for (final key in _allowedEnvironmentKeys) {
    final value = parentEnvironment[key];
    if (value != null) {
      environment[key] = value;
    }
  }
  environment['CARGO_TARGET_DIR'] = cargoTargetDir;
  return environment;
}

/// Redacts `logging` `[CONFIG]` blocks, sensitive env assignments, full raw
/// proxy env values, and URL/proxy credentials (with or without scheme,
/// including raw `/`, `?`, and `#` in passwords) before echoing hook failure
/// output. When [truncated] is `true`, the first partial line is discarded (or
/// replaced with `[truncated]` when it is the only line).
String sanitizeHookOutput(
  String output, {
  Map<String, String> parentEnvironment = const {},
  bool truncated = false,
}) {
  if (output.isEmpty) {
    return output;
  }

  var working = output;
  if (truncated) {
    final firstNewline = working.indexOf('\n');
    if (firstNewline < 0) {
      return '[truncated]';
    }
    working = working.substring(firstNewline + 1);
    if (working.isEmpty) {
      return '[truncated]';
    }
  }

  final proxySecrets = _extractProxySecrets(parentEnvironment);
  final lines = working.split('\n');
  final buffer = StringBuffer();
  var inConfigBlock = false;

  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    final trimmed = line.trimLeft();
    if (inConfigBlock) {
      if (_isLogLevelHeader(trimmed)) {
        inConfigBlock = false;
      } else {
        continue;
      }
    }
    if (trimmed.startsWith('[CONFIG] ')) {
      inConfigBlock = true;
      line = '[redacted config/env line]';
    } else if (_isSensitiveDumpLine(trimmed)) {
      line = '[redacted config/env line]';
    } else {
      for (final secret in proxySecrets) {
        if (line.contains(secret)) {
          line = line.replaceAll(secret, '[redacted]');
        }
      }
      line = _redactUrlUserInfo(line);
    }
    buffer.write(line);
    if (i < lines.length - 1) {
      buffer.write('\n');
    }
  }

  return buffer.toString();
}

final RegExp _logLevelHeaderPattern = RegExp(r'^\[[A-Z]+\] ');

bool _isLogLevelHeader(String trimmed) =>
    _logLevelHeaderPattern.hasMatch(trimmed);

bool _isSensitiveDumpLine(String trimmed) =>
    trimmed.startsWith('CONFIG=') ||
    trimmed.startsWith('CONFIG:') ||
    trimmed.startsWith('CONFIG ') ||
    trimmed.contains('GH_TOKEN=') ||
    trimmed.contains('CARGO_REGISTRY_TOKEN=') ||
    trimmed.contains('OT_BANNED_TERMS=');

const Set<String> _credentialProxyKeys = {
  'HTTP_PROXY',
  'HTTPS_PROXY',
  'ALL_PROXY',
  'http_proxy',
  'https_proxy',
  'all_proxy',
};

List<String> _extractProxySecrets(Map<String, String> parentEnvironment) {
  final secrets = <String>{};
  for (final key in _credentialProxyKeys) {
    final raw = parentEnvironment[key];
    if (raw == null || raw.isEmpty) {
      continue;
    }
    secrets.add(raw);
    final schemeEnd = raw.indexOf('://');
    final authority = schemeEnd >= 0 ? raw.substring(schemeEnd + 3) : raw;
    final atIndex = authority.lastIndexOf('@');
    if (atIndex > 0) {
      final userInfo = authority.substring(0, atIndex);
      if (userInfo.isNotEmpty) {
        secrets.add(userInfo);
      }
      final colon = userInfo.indexOf(':');
      if (colon >= 0 && colon + 1 < userInfo.length) {
        final password = userInfo.substring(colon + 1);
        if (password.isNotEmpty) {
          secrets.add(password);
        }
      }
    }
  }
  final ordered = secrets.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  return ordered;
}

String _redactUrlUserInfo(String line) {
  final buffer = StringBuffer();
  var index = 0;
  while (index < line.length) {
    final code = line.codeUnitAt(index);
    if (code <= 0x20) {
      buffer.writeCharCode(code);
      index++;
      continue;
    }
    var end = index;
    while (end < line.length && line.codeUnitAt(end) > 0x20) {
      end++;
    }
    buffer.write(_redactTokenUserInfo(line.substring(index, end)));
    index = end;
  }
  return buffer.toString();
}

String _redactTokenUserInfo(String token) {
  final schemeEnd = token.indexOf('://');
  if (schemeEnd >= 0) {
    final prefix = _redactSchemelessUserInfo(token.substring(0, schemeEnd));
    final authorityStart = schemeEnd + 3;
    final atIndex = token.lastIndexOf('@');
    if (atIndex >= authorityStart) {
      return '$prefix${token.substring(schemeEnd, authorityStart)}[redacted]${token.substring(atIndex)}';
    }
    return '$prefix${token.substring(schemeEnd)}';
  }
  return _redactSchemelessUserInfo(token);
}

String _redactSchemelessUserInfo(String segment) {
  final atIndex = segment.lastIndexOf('@');
  if (atIndex > 0 && segment.substring(0, atIndex).contains(':')) {
    return '[redacted]${segment.substring(atIndex)}';
  }
  return segment;
}

/// Runs [executable] with [arguments] using an isolated environment, draining
/// stdout and stderr concurrently into bounded tail buffers.
///
/// If the process exceeds [timeout] while still running, its descendant tree is
/// terminated (`SIGTERM` then identity-verified `SIGKILL` on POSIX; `taskkill`
/// on Windows). If the process exits normally and an orphan descendant holds
/// stdout/stderr open past [timeout], the stream subscriptions are cancelled
/// and `-1` is returned without signalling the exited root PID; such an orphan
/// descendant may survive.
Future<HookProcessResult> runHookProcess(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
  required Map<String, String> environment,
  Duration timeout = defaultHookTimeout,
  int maxOutputBytes = defaultMaxOutputBytes,
}) async {
  final stopwatch = Stopwatch()..start();
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
    includeParentEnvironment: false,
  );

  final stdoutTail = BoundedByteTail(maxOutputBytes);
  final stderrTail = BoundedByteTail(maxOutputBytes);
  final stdoutSub = process.stdout.listen(stdoutTail.add);
  final stderrSub = process.stderr.listen(stderrTail.add);
  final stdoutDone = stdoutSub.asFuture<void>();
  final stderrDone = stderrSub.asFuture<void>();

  var timedOut = false;
  String? cleanupWarning;
  int exitCode;
  try {
    exitCode = await process.exitCode.timeout(timeout);
  } on TimeoutException {
    timedOut = true;
    final termination = await _terminateProcessTree(process);
    exitCode = termination.exitCode;
    cleanupWarning = termination.cleanupWarning;
  }

  if (timedOut) {
    await stdoutSub.cancel();
    await stderrSub.cancel();
  } else {
    final remaining = timeout - stopwatch.elapsed;
    try {
      await Future.wait([stdoutDone, stderrDone])
          .timeout(remaining.isNegative ? Duration.zero : remaining);
    } on TimeoutException {
      // Never signal `rootPid` or walk from it once `process.exitCode` has completed.
      timedOut = true;
      exitCode = -1;
      cleanupWarning = 'stream drain timed out after child exited; an orphan descendant holding stdio open may survive';
      await stdoutSub.cancel();
      await stderrSub.cancel();
    }
  }

  return HookProcessResult(
    exitCode: exitCode,
    timedOut: timedOut,
    stdout: stdoutTail.toUtf8String(),
    stderr: stderrTail.toUtf8String(),
    stdoutTruncated: stdoutTail.truncated,
    stderrTruncated: stderrTail.truncated,
    cleanupWarning: cleanupWarning,
  );
}

Future<({int exitCode, String? cleanupWarning})> _terminateProcessTree(
  Process process,
) async {
  final rootPid = process.pid;
  if (Platform.isWindows) {
    String? warning;
    try {
      final result = await Process.run('taskkill', [
        '/T',
        '/F',
        '/PID',
        '$rootPid',
      ]);
      if (result.exitCode != 0) {
        warning =
            'incomplete process-tree cleanup: taskkill exited ${result.exitCode}';
        process.kill();
      }
    } on ProcessException catch (error) {
      warning = 'incomplete process-tree cleanup: taskkill failed ($error)';
      process.kill();
    }
    final exitCode = await process.exitCode.timeout(
      const Duration(seconds: 2),
      onTimeout: () => -1,
    );
    return (exitCode: exitCode == 0 ? -1 : exitCode, cleanupWarning: warning);
  }

  final warnings = <String>[];
  final snapshot = collectDescendantIdentities(rootPid);
  if (snapshot.warning != null) {
    warnings.add(snapshot.warning!);
  }
  final rootStartId = snapshot.rootStartId;
  final descendants = snapshot.descendants;
  for (final desc in descendants.reversed) {
    Process.killPid(desc.pid);
  }
  Process.killPid(rootPid);

  final int? waitedExitCode = await process.exitCode
      .then<int?>((code) => code)
      .timeout(const Duration(seconds: 2), onTimeout: () => null);
  final rootExited = waitedExitCode != null;

  // Re-verify process identity (PID + start time) before sending SIGKILL so a
  // reused PID is never killed. Distinguish "process gone" from "lookup failed".
  final pidsToVerify = <int>[
    if (!rootExited) rootPid,
    for (final desc in descendants) desc.pid,
  ];
  if (pidsToVerify.isNotEmpty) {
    final recheck = _readProcessStartIds(pidsToVerify);
    if (recheck.warning != null) {
      warnings.add(recheck.warning!);
    }
    if (!rootExited &&
        rootStartId != null &&
        recheck.startIds[rootPid] == rootStartId) {
      Process.killPid(rootPid, ProcessSignal.sigkill);
    }
    for (final desc in descendants.reversed) {
      if (recheck.startIds[desc.pid] == desc.startId) {
        Process.killPid(desc.pid, ProcessSignal.sigkill);
      }
    }
  }

  final exitCode = (waitedExitCode == null || waitedExitCode == 0)
      ? -1
      : waitedExitCode;
  return (
    exitCode: exitCode,
    cleanupWarning: warnings.isEmpty ? null : warnings.join('; '),
  );
}

/// Collects descendant process identities and the root start time for [rootPid].
///
/// On Linux (or when [procDir] is supplied explicitly), inspects
/// `<procDir>/<pid>/stat` using `latin1` encoding and records any parse or read
/// errors in `warning`.
({
  List<({int pid, String startId})> descendants,
  String? rootStartId,
  String? warning,
})
collectDescendantIdentities(int rootPid, {Directory? procDir}) {
  final childrenByParent = <int, List<int>>{};
  final startIdsByPid = <int, String>{};
  final errors = <String>[];

  if (procDir != null || Platform.isLinux) {
    final effectiveProcDir = procDir ?? Directory('/proc');
    if (!effectiveProcDir.existsSync()) {
      return (
        descendants: const [],
        rootStartId: null,
        warning:
            'incomplete process-tree cleanup: ${effectiveProcDir.path} is unavailable',
      );
    }
    final List<FileSystemEntity> entries;
    try {
      entries = effectiveProcDir.listSync(followLinks: false);
    } on FileSystemException catch (error) {
      return (
        descendants: const [],
        rootStartId: null,
        warning:
            'incomplete process-tree cleanup: could not list ${effectiveProcDir.path} (${error.message})',
      );
    }
    for (final entry in entries) {
      if (entry is! Directory) continue;
      final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
      final pid = name == null ? null : int.tryParse(name);
      if (pid == null) continue;
      final parsed = parseLinuxProcStat(pid, procDir: effectiveProcDir);
      if (parsed.stat != null) {
        childrenByParent.putIfAbsent(parsed.stat!.ppid, () => <int>[]).add(pid);
        startIdsByPid[pid] = parsed.stat!.startId;
      } else if (parsed.error != null) {
        errors.add(parsed.error!);
      }
    }
  } else {
    try {
      final result = Process.runSync('ps', ['-eo', 'pid=,ppid=,lstart=']);
      if (result.exitCode != 0) {
        return (
          descendants: const [],
          rootStartId: null,
          warning:
              'incomplete process-tree cleanup: ps exited ${result.exitCode}',
        );
      }
      for (final line in result.stdout.toString().split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final parts = trimmed.split(RegExp(r'\s+'));
        if (parts.length < 3) continue;
        final pid = int.tryParse(parts[0]);
        final ppid = int.tryParse(parts[1]);
        final startId = parts.sublist(2).join(' ');
        if (pid != null && ppid != null && startId.isNotEmpty) {
          childrenByParent.putIfAbsent(ppid, () => <int>[]).add(pid);
          startIdsByPid[pid] = startId;
        }
      }
    } on ProcessException catch (error) {
      return (
        descendants: const [],
        rootStartId: null,
        warning: 'incomplete process-tree cleanup: ps failed ($error)',
      );
    }
  }

  final descendants = <({int pid, String startId})>[];
  final queue = <int>[rootPid];
  final seen = <int>{rootPid};
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    final children = childrenByParent[current];
    if (children == null) continue;
    for (final child in children) {
      if (seen.add(child)) {
        final startId = startIdsByPid[child];
        if (startId != null) {
          descendants.add((pid: child, startId: startId));
        }
        queue.add(child);
      }
    }
  }
  final warning = errors.isEmpty
      ? null
      : 'incomplete process-tree cleanup: ${errors.join(', ')}';
  return (
    descendants: descendants,
    rootStartId: startIdsByPid[rootPid],
    warning: warning,
  );
}

/// Parses parent PID and start time (field 22) from `<procDir>/<pid>/stat`.
///
/// Decodes with `latin1` so a 15-byte-truncated multibyte UTF-8 process name
/// inside `(comm)` never causes decoding to fail.
({({int ppid, String startId})? stat, String? error}) parseLinuxProcStat(
  int pid, {
  Directory? procDir,
}) {
  final path = '${(procDir ?? Directory('/proc')).path}/$pid/stat';
  try {
    final stat = File(path).readAsStringSync(encoding: latin1);
    final closeParen = stat.lastIndexOf(')');
    if (closeParen < 0 || closeParen + 2 >= stat.length) {
      return (stat: null, error: 'malformed $path');
    }
    final fields = stat.substring(closeParen + 2).trim().split(' ');
    // Field 22 in /proc/<pid>/stat is index 19 after the closing ')' of comm.
    if (fields.length <= 19) {
      return (stat: null, error: 'truncated $path');
    }
    final ppid = int.tryParse(fields[1]);
    final startId = fields[19];
    if (ppid == null || startId.isEmpty) {
      return (stat: null, error: 'invalid fields in $path');
    }
    return (stat: (ppid: ppid, startId: startId), error: null);
  } on FileSystemException catch (error) {
    // ENOENT (2) or ESRCH (3) means the process exited; anything else is a lookup failure.
    final code = error.osError?.errorCode;
    if (code == 2 || code == 3) {
      return (stat: null, error: null);
    }
    return (stat: null, error: 'failed to read $path: ${error.message}');
  }
}

({Map<int, String> startIds, String? warning}) _readProcessStartIds(
  Iterable<int> pids,
) {
  final startIds = <int, String>{};
  final errors = <String>[];
  if (Platform.isLinux) {
    if (!Directory('/proc').existsSync()) {
      return (
        startIds: startIds,
        warning: 'incomplete process-tree cleanup: /proc is unavailable during SIGKILL check',
      );
    }
    for (final pid in pids) {
      final parsed = parseLinuxProcStat(pid);
      if (parsed.stat != null) {
        startIds[pid] = parsed.stat!.startId;
      } else if (parsed.error != null) {
        errors.add(parsed.error!);
      }
    }
    return (
      startIds: startIds,
      warning: errors.isEmpty
          ? null
          : 'incomplete process-tree cleanup: ${errors.join(', ')}',
    );
  }
  try {
    final result = Process.runSync('ps', ['-eo', 'pid=,ppid=,lstart=']);
    if (result.exitCode != 0) {
      return (
        startIds: startIds,
        warning:
            'incomplete process-tree cleanup: ps exited ${result.exitCode} during SIGKILL check',
      );
    }
    final wanted = pids.toSet();
    for (final line in result.stdout.toString().split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.length < 3) continue;
      final pid = int.tryParse(parts[0]);
      if (pid != null && wanted.contains(pid)) {
        final startId = parts.sublist(2).join(' ');
        if (startId.isNotEmpty) {
          startIds[pid] = startId;
        }
      }
    }
    return (startIds: startIds, warning: null);
  } on ProcessException catch (error) {
    return (
      startIds: startIds,
      warning:
          'incomplete process-tree cleanup: ps failed during SIGKILL check ($error)',
    );
  }
}

/// Extracts and type-checks the emitted code asset file path from `output.json`.
({String? file, String? error}) extractAssetFile(
  Object? decoded, {
  String assetId = _assetId,
}) {
  if (decoded is! Map<String, Object?>) {
    return (file: null, error: 'output.json is not a JSON object');
  }
  final status = decoded['status'];
  if (status != 'success') {
    return (file: null, error: 'hook status was "$status"');
  }
  final assets = decoded['assets'];
  if (assets is! List<Object?>) {
    return (file: null, error: 'output.json has no assets list');
  }

  for (final item in assets) {
    if (item is! Map<String, Object?>) continue;
    if (item['type'] != 'code_assets/code') continue;
    final encoding = item['encoding'];
    if (encoding is! Map<String, Object?>) continue;
    if (encoding['id'] != assetId) continue;
    final rawFile = encoding['file'];
    if (rawFile is! String || rawFile.isEmpty) {
      return (
        file: null,
        error: 'code asset encoding.file is not a non-empty string',
      );
    }
    return (file: rawFile, error: null);
  }

  return (file: null, error: 'hook produced no code asset for $assetId');
}

/// Validates that [artifactPath] is a non-empty regular file (not a symlink)
/// whose resolved path lies strictly inside `<targetDir>/<triple>/release/`.
({int? size, String? error}) validateEmittedArtifact({
  required String artifactPath,
  required Directory targetDir,
  required String triple,
  required String expectedExtension,
}) {
  if (!artifactPath.endsWith(expectedExtension)) {
    return (
      size: null,
      error: 'expected $expectedExtension artifact, got $artifactPath',
    );
  }

  final entityType = FileSystemEntity.typeSync(
    artifactPath,
    followLinks: false,
  );
  if (entityType != FileSystemEntityType.file) {
    return (
      size: null,
      error:
          'emitted artifact must be a regular file (found $entityType): $artifactPath',
    );
  }

  final String resolvedTargetDir;
  final String resolvedArtifactPath;
  try {
    resolvedTargetDir = targetDir.resolveSymbolicLinksSync();
    resolvedArtifactPath = File(artifactPath).resolveSymbolicLinksSync();
  } on FileSystemException catch (error) {
    return (
      size: null,
      error: 'could not resolve artifact paths: ${error.message}',
    );
  }

  final separator = Platform.pathSeparator;
  final targetBase = resolvedTargetDir.endsWith(separator)
      ? resolvedTargetDir.substring(0, resolvedTargetDir.length - 1)
      : resolvedTargetDir;
  final tripleDirPath = '$targetBase$separator$triple';
  final expectedReleaseDirPath = '$tripleDirPath${separator}release';
  final tripleType = FileSystemEntity.typeSync(
    tripleDirPath,
    followLinks: false,
  );
  final releaseType = FileSystemEntity.typeSync(
    expectedReleaseDirPath,
    followLinks: false,
  );
  if (tripleType != FileSystemEntityType.directory ||
      releaseType != FileSystemEntityType.directory) {
    return (
      size: null,
      error:
          'emitted artifact is outside expected directory $expectedReleaseDirPath: $resolvedArtifactPath',
    );
  }

  final normalizedDir = '$expectedReleaseDirPath$separator';
  final matchesPrefix = Platform.isWindows
      ? resolvedArtifactPath.toLowerCase().startsWith(
          normalizedDir.toLowerCase(),
        )
      : resolvedArtifactPath.startsWith(normalizedDir);
  if (!matchesPrefix || resolvedArtifactPath.length <= normalizedDir.length) {
    return (
      size: null,
      error:
          'emitted artifact is outside expected directory $expectedReleaseDirPath: $resolvedArtifactPath',
    );
  }

  final size = File(resolvedArtifactPath).lengthSync();
  if (size == 0) {
    return (size: null, error: 'emitted artifact is empty: $artifactPath');
  }

  return (size: size, error: null);
}

/// Maps a host [Abi] to its target name, refusing unsupported ABIs.
String hostTargetNameForAbi(Abi abi) => switch (abi) {
  Abi.linuxX64 => 'linux-x64',
  Abi.linuxArm64 => 'linux-arm64',
  Abi.macosX64 => 'macos-x64',
  Abi.macosArm64 => 'macos-arm64',
  Abi.windowsX64 => 'windows-x64',
  Abi.windowsArm64 => 'windows-arm64',
  _ => throw UnsupportedError('unsupported host ABI $abi'),
};

/// CLI entry point for verifying `hook/build.dart` outputs.
Future<void> main(List<String> args) async {
  var linkModes = const ['dynamic'];
  var useApple = false;
  final requested = <String>[];

  for (final arg in args) {
    if (arg == '--help' || arg == '-h') {
      _printUsage(stdout);
      return;
    } else if (arg == '--apple') {
      useApple = true;
    } else if (arg.startsWith('--link-mode=')) {
      final mode = arg.substring('--link-mode='.length);
      linkModes = switch (mode) {
        'dynamic' => const ['dynamic'],
        'static' => const ['static'],
        'both' => const ['dynamic', 'static'],
        _ => _failUsage(
          'unknown --link-mode "$mode" (expected dynamic, static, or both)',
        ),
      };
    } else if (arg.startsWith('-')) {
      _failUsage('unknown option "$arg"');
    } else {
      requested.add(arg);
    }
  }

  final packageRoot = Directory.current.absolute;
  final hookFile = File.fromUri(packageRoot.uri.resolve('hook/build.dart'));
  if (!hookFile.existsSync()) {
    stderr.writeln(
      'hook/build.dart not found under ${packageRoot.path}; run from packages/open_transport_native.',
    );
    exit(64);
  }

  final targetNames = <String>[
    if (useApple) ..._appleTargets,
    ...requested,
    if (!useApple && requested.isEmpty) _hostTargetName(),
  ];

  final targets = <_Target>[];
  for (final name in targetNames) {
    final target = _targets[name];
    if (target == null) {
      _failUsage('unknown target "$name" (known: ${_targets.keys.join(', ')})');
    }
    targets.add(target);
  }

  final workRoot = Directory.fromUri(
    packageRoot.uri.resolve('.dart_tool/verify_hook/'),
  )..createSync(recursive: true);
  final sharedDir = Directory.fromUri(workRoot.uri.resolve('shared/'))
    ..createSync(recursive: true);
  final targetDir = Directory.fromUri(workRoot.uri.resolve('target/'))
    ..createSync(recursive: true);

  for (final target in targets) {
    for (final linkMode in linkModes) {
      await _verifyOne(
        packageRoot: packageRoot,
        workRoot: workRoot,
        sharedDir: sharedDir,
        targetDir: targetDir,
        target: target,
        linkMode: linkMode,
      );
    }
  }
}

Future<void> _verifyOne({
  required Directory packageRoot,
  required Directory workRoot,
  required Directory sharedDir,
  required Directory targetDir,
  required _Target target,
  required String linkMode,
}) async {
  stdout.writeln('Checking ${target.name} (${target.triple}, $linkMode)...');
  await stdout.flush();
  final runDir = Directory.fromUri(
    workRoot.uri.resolve('${target.name}-$linkMode/'),
  )..createSync(recursive: true);
  final inputFile = File.fromUri(runDir.uri.resolve('input.json'));
  final outputFile = File.fromUri(runDir.uri.resolve('output.json'));
  if (outputFile.existsSync()) {
    outputFile.deleteSync();
  }

  final input = <String, Object?>{
    'assets': <String, Object?>{},
    'config': <String, Object?>{
      'build_asset_types': const ['code_assets/code'],
      'extensions': <String, Object?>{
        'code_assets': target.codeAssetsConfig(linkMode),
      },
      'linking_enabled': false,
    },
    'out_dir_shared': sharedDir.uri.toFilePath(),
    'out_file': outputFile.uri.toFilePath(),
    'package_name': _packageName,
    'package_root': packageRoot.uri.toFilePath(),
    'user_defines': <String, Object?>{},
  };
  inputFile.writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert(input),
  );

  final environment = buildHookEnvironment(
    Platform.environment,
    cargoTargetDir: targetDir.path,
  );
  final result = await runHookProcess(
    Platform.resolvedExecutable,
    ['hook/build.dart', '--config=${inputFile.path}'],
    workingDirectory: packageRoot.path,
    environment: environment,
  );
  if (result.timedOut || result.exitCode != 0) {
    final reason = result.timedOut
        ? 'hook timed out after ${defaultHookTimeout.inSeconds}s'
        : 'hook exited ${result.exitCode}';
    stderr.writeln(
      'FAIL ${target.name} (${target.triple}, $linkMode): $reason',
    );
    if (result.cleanupWarning != null) {
      stderr.writeln('WARNING: ${result.cleanupWarning}');
    }
    if (result.stdoutTruncated) {
      stderr.writeln(
        '... [stdout truncated to last $defaultMaxOutputBytes bytes]',
      );
    }
    if (result.stdout.isNotEmpty) {
      stderr.write(
        sanitizeHookOutput(
          result.stdout,
          parentEnvironment: Platform.environment,
          truncated: result.stdoutTruncated,
        ),
      );
    }
    if (result.stderrTruncated) {
      stderr.writeln(
        '... [stderr truncated to last $defaultMaxOutputBytes bytes]',
      );
    }
    if (result.stderr.isNotEmpty) {
      stderr.write(
        sanitizeHookOutput(
          result.stderr,
          parentEnvironment: Platform.environment,
          truncated: result.stderrTruncated,
        ),
      );
    }
    exit(1);
  }

  if (!outputFile.existsSync()) {
    stderr.writeln(
      'FAIL ${target.name} (${target.triple}, $linkMode): hook wrote no output.json',
    );
    exit(1);
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(outputFile.readAsStringSync());
  } on FormatException catch (error) {
    stderr.writeln(
      'FAIL ${target.name} (${target.triple}, $linkMode): output.json is invalid JSON: ${error.message}',
    );
    exit(1);
  }

  final asset = extractAssetFile(decoded);
  if (asset.file == null) {
    stderr.writeln(
      'FAIL ${target.name} (${target.triple}, $linkMode): ${asset.error}',
    );
    exit(1);
  }

  final validation = validateEmittedArtifact(
    artifactPath: asset.file!,
    targetDir: targetDir,
    triple: target.triple,
    expectedExtension: target.expectedExtension(linkMode),
  );
  if (validation.size == null) {
    stderr.writeln(
      'FAIL ${target.name} (${target.triple}, $linkMode): ${validation.error}',
    );
    exit(1);
  }

  stdout.writeln(
    'OK ${target.name} (${target.triple}, $linkMode): ${asset.file} (${validation.size} bytes)',
  );
  await stdout.flush();
}

String _hostTargetName() {
  try {
    return hostTargetNameForAbi(Abi.current());
  } on UnsupportedError catch (error) {
    _failUsage(error.message ?? 'unsupported host ABI');
  }
}

Never _failUsage(String message) {
  stderr.writeln(message);
  _printUsage(stderr);
  exit(64);
}

void _printUsage(IOSink sink) {
  sink
    ..writeln(
      'usage: dart tool/verify_hook.dart [--apple] [--link-mode=dynamic|static|both] [target ...]',
    )
    ..writeln('targets: ${_targets.keys.join(', ')}');
}
