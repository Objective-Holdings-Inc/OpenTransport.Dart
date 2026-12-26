// The VM side of the live Chrome WebSocket test (`test/live_chrome_test.dart`).
//
// Validates the page origin sent over `spawnHybridUri`, starts the built `WebSocketHost.dll` with
// `--allow-origin <origin>`, captures stdout/stderr within fixed bounds, forwards the bound `ws://`
// URI to the page, tracks `closed ...` lines, and stops the host when the page sends `stop`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:stream_channel/stream_channel.dart';

/// How long the host may take to print `url=` and `ready`.
const _startupDeadline = Duration(seconds: 30);

/// How long the host may take to exit after its stdin closes.
const _exitDeadline = Duration(seconds: 20);

/// Maximum bytes buffered per host pipe (`stdout` and `stderr` each).
const int hostPipeMaxBytes = 256 * 1024;

/// Maximum bytes buffered per child pipe in `live_chrome_driver_test.dart`.
const int driverPipeMaxBytes = 1024 * 1024;

/// Returns `null` when [message] is a canonical `http` or `https` browser origin, or an error
/// description otherwise without echoing raw input or credentials.
String? validateBrowserOrigin(Object? message) {
  if (message is! String || message.isEmpty) {
    return 'the page sent no origin';
  }
  for (var i = 0; i < message.length; i++) {
    final unit = message.codeUnitAt(i);
    if (unit < 0x21 || unit > 0x7E) {
      return 'invalid origin: must be printable ASCII without whitespace';
    }
  }
  final uri = Uri.tryParse(message);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      (uri.hasPort && uri.port == 0) ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return 'invalid origin';
  }
  try {
    if (uri.origin != message) {
      return 'non-canonical origin';
    }
  } on StateError {
    return 'invalid origin';
  }
  return null;
}

/// Buffers bytes from a child process pipe up to [maxBytes].
///
/// When a chunk would exceed [maxBytes], stops appending, marks [overflowed], invokes [onOverflow]
/// once, and cancels the upstream subscription.
final class BoundedPipeCapture {
  /// Creates a capture for [name] bounded to [maxBytes].
  BoundedPipeCapture({
    required this.name,
    required this.maxBytes,
    required this.onOverflow,
  });

  /// Human-readable pipe name used in error messages.
  final String name;

  /// Maximum total bytes buffered before triggering overflow.
  final int maxBytes;

  /// Called once when the pipe exceeds [maxBytes].
  final void Function() onOverflow;

  final BytesBuilder _bytes = BytesBuilder(copy: false);
  int _captured = 0;
  bool _overflowed = false;
  StreamSubscription<List<int>>? _subscription;
  StreamController<List<int>>? _forward;
  final Completer<void> _done = Completer<void>();

  /// Whether the pipe exceeded [maxBytes].
  bool get overflowed => _overflowed;

  /// Number of bytes buffered (at most [maxBytes]).
  int get capturedBytes => _captured;

  /// Human-readable overflow error, or `null` when within [maxBytes].
  String? get overflowError =>
      _overflowed ? '$name exceeded $maxBytes bytes' : null;

  /// Completes when the pipe closes, overflows, or is cancelled.
  Future<void> get done => _done.future;

  /// Decoded text captured before EOF or overflow.
  String get text => utf8.decode(_bytes.toBytes(), allowMalformed: true);

  /// Starts draining [source] into the bounded buffer.
  void drain(Stream<List<int>> source) {
    _listen(source, forward: false);
  }

  /// Starts watching [source], forwarding accepted chunks to the returned stream while enforcing
  /// [maxBytes] on total bytes read from [source].
  Stream<List<int>> watch(Stream<List<int>> source) {
    final controller = StreamController<List<int>>();
    _forward = controller;
    _listen(source, forward: true);
    return controller.stream;
  }

  void _listen(Stream<List<int>> source, {required bool forward}) {
    _subscription = source.listen(
      (chunk) {
        if (_overflowed) {
          return;
        }
        if (_captured + chunk.length > maxBytes) {
          _overflowed = true;
          onOverflow();
          if (forward) {
            final controller = _forward;
            if (controller != null && !controller.isClosed) {
              controller.addError(StateError(overflowError!));
              unawaited(controller.close());
            }
          }
          unawaited(_subscription?.cancel());
          _finish();
          return;
        }
        _captured += chunk.length;
        _bytes.add(chunk);
        if (forward) {
          final controller = _forward;
          if (controller != null && !controller.isClosed) {
            controller.add(chunk);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (forward) {
          final controller = _forward;
          if (controller != null && !controller.isClosed) {
            controller.addError(error, stackTrace);
          }
        }
        _finish();
      },
      onDone: () {
        if (forward) {
          final controller = _forward;
          if (controller != null && !controller.isClosed) {
            unawaited(controller.close());
          }
        }
        _finish();
      },
      cancelOnError: true,
    );
  }

  /// Cancels the upstream subscription and closes any forwarded stream.
  Future<void> cancel() async {
    await _subscription?.cancel();
    final controller = _forward;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
    _finish();
  }

  void _finish() {
    if (!_done.isCompleted) {
      _done.complete();
    }
  }
}

/// Hybrid entry point spawned by `test/live_chrome_test.dart`.
Future<void> hybridMain(StreamChannel<Object?> channel, Object? message) async {
  final originError = validateBrowserOrigin(message);
  if (originError != null) {
    channel.sink.add({'error': originError});
    return;
  }
  final origin = message! as String;
  final host = Platform.environment['OT_WS_HOST'];
  if (host == null || host.isEmpty || !File(host).existsSync()) {
    channel.sink.add({
      'skip':
          'OT_WS_HOST must be the path of the built WebSocketHost.dll. '
          'Run via test/live_chrome_driver_test.dart.',
    });
    return;
  }
  try {
    final version = await Process.run('dotnet', ['--version']);
    if (version.exitCode != 0) {
      channel.sink.add({'skip': 'dotnet --version exited ${version.exitCode}'});
      return;
    }
  } on ProcessException {
    channel.sink.add({'skip': 'dotnet is not on PATH'});
    return;
  }

  final commands = StreamIterator<Object?>(channel.stream);
  final process = await Process.start('dotnet', [
    host,
    '4',
    '15',
    'false',
    '10',
    '--allow-origin',
    origin,
  ]);
  var exited = false;
  unawaited(process.exitCode.then((_) => exited = true));
  void killHost() {
    if (!exited) {
      process.kill(ProcessSignal.sigkill);
    }
  }

  final stderrCapture = BoundedPipeCapture(
    name: 'host stderr',
    maxBytes: hostPipeMaxBytes,
    onOverflow: killHost,
  )..drain(process.stderr);
  final stdoutCapture = BoundedPipeCapture(
    name: 'host stdout',
    maxBytes: hostPipeMaxBytes,
    onOverflow: killHost,
  );
  final lines = StreamIterator<String>(
    stdoutCapture
        .watch(process.stdout)
        .transform(utf8.decoder)
        .transform(const LineSplitter()),
  );
  final closedLines = <String>[];
  var drainerStarted = false;
  try {
    String? url;
    var ready = false;
    try {
      while (!ready) {
        final hasNext = await lines.moveNext().timeout(_startupDeadline);
        if (!hasNext) {
          break;
        }
        final line = lines.current;
        if (line.startsWith('url=')) {
          url = line.substring(4);
        } else if (line == 'ready') {
          ready = true;
        } else if (line.startsWith('closed ')) {
          closedLines.add(line);
        }
      }
    } on Object catch (error) {
      final overflow =
          stdoutCapture.overflowError ?? stderrCapture.overflowError;
      final detail = overflow ?? 'the host did not start: $error';
      channel.sink.add({'error': '$detail\n${stderrCapture.text}'});
      return;
    }
    final startupOverflow =
        stdoutCapture.overflowError ?? stderrCapture.overflowError;
    if (startupOverflow != null) {
      channel.sink.add({'error': '$startupOverflow\n${stderrCapture.text}'});
      return;
    }
    if (!ready || url == null || url.isEmpty) {
      channel.sink.add({
        'error': 'unexpected host output\n${stdoutCapture.text}\n${stderrCapture.text}',
      });
      return;
    }

    channel.sink.add({'baseAddress': url});
    drainerStarted = true;
    final drainDone = () async {
      try {
        while (await lines.moveNext()) {
          final line = lines.current;
          if (line.startsWith('closed ')) {
            closedLines.add(line);
          }
        }
      } on StateError {
        // Pipe overflow stops forwarding with a StateError recorded on stdoutCapture.
      }
    }();

    try {
      await commands.moveNext();
      final beforeStopOverflow =
          stdoutCapture.overflowError ?? stderrCapture.overflowError;
      if (beforeStopOverflow != null) {
        channel.sink.add({
          'error':
              '$beforeStopOverflow\nstdout: ${stdoutCapture.text}\nstderr: ${stderrCapture.text}',
        });
        return;
      }
      await process.stdin.close();
      final code = await process.exitCode.timeout(_exitDeadline);
      exited = true;
      await Future.wait([stdoutCapture.done, stderrCapture.done, drainDone]);
      final afterStopOverflow =
          stdoutCapture.overflowError ?? stderrCapture.overflowError;
      if (afterStopOverflow != null) {
        channel.sink.add({
          'error':
              '$afterStopOverflow\nstdout: ${stdoutCapture.text}\nstderr: ${stderrCapture.text}',
        });
        return;
      }
      channel.sink.add({
        'exitCode': code,
        'errors': stderrCapture.text,
        'closed': closedLines,
      });
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      exited = true;
      channel.sink.add({
        'error':
            'the host did not exit within $_exitDeadline of its stdin closing\n'
            'stdout: ${stdoutCapture.text}\nstderr: ${stderrCapture.text}',
      });
    }
  } finally {
    if (!exited) {
      process.kill(ProcessSignal.sigkill);
    }
    if (!drainerStarted) {
      await lines.cancel();
    }
    await stdoutCapture.cancel();
    await stderrCapture.cancel();
    await commands.cancel();
  }
}
