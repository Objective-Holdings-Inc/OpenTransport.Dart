// The VM side of the live Chrome test: it runs in the test runner's process, started by the page with `spawnHybridUri`.
//
// The page sends its own origin, which a `dart test -p chrome` page cannot know before it runs (the runner picks the port).
// This validates that the origin is a canonical `http` or `https` origin, starts
// `dotnet <OT_NOTES_HOST> --serve --allow-origin <that origin>` (the host takes exact origins only), reads the address and
// the certificate hash it prints, and answers the page with them. When the page sends `stop` it closes the stdin of the
// host, which the host takes as its end (`--serve` listens until stdin closes), waits for it to exit and answers with its
// exit code; a host that does not exit in time or overflows its bounded stdout/stderr buffers is killed with SIGKILL and
// reported as an error. The runner kills this isolate when the channel closes, so the page must send `stop` first; should
// the page crash, the exit of the runner closes the pipe too, and the host ends with it.
//
// When there is no `dotnet` or no dll the answer is `{skip: reason}`, and when the host fails `{error: reason}`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:stream_channel/stream_channel.dart';

/// How long the host may take to print its three lines.
const _startupDeadline = Duration(seconds: 30);

/// How long the host may take to exit after its stdin closed.
///
/// Covers two sequential 5 s WebTransport close/stream-dispose timeouts when
/// stdin closes before the server observes the peer close.
const _exitDeadline = Duration(seconds: 20);

/// Maximum bytes buffered per host pipe (`stdout` and `stderr` each).
const hostPipeMaxBytes = 256 * 1024;

/// Maximum bytes buffered per child pipe in `live_driver_test.dart`.
const driverPipeMaxBytes = 1024 * 1024;

/// Returns `null` when [message] is a canonical `http` or `https` browser
/// origin matching `NotesArguments.TryReadOrigin`, or an error message
/// otherwise.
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
/// When a chunk would exceed [maxBytes], stops appending, marks [overflowed],
/// invokes `onOverflow` once (so the caller can kill the child with SIGKILL),
/// and cancels the upstream subscription.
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

  /// Starts watching [source], forwarding accepted chunks to the returned
  /// stream while enforcing [maxBytes] on the total bytes read from [source].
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

Future<void> hybridMain(StreamChannel<Object?> channel, Object? message) async {
  final originError = validateBrowserOrigin(message);
  if (originError != null) {
    channel.sink.add({'error': originError});
    return;
  }
  final origin = message! as String;
  final host = Platform.environment['OT_NOTES_HOST'];
  if (host == null || host.isEmpty || !File(host).existsSync()) {
    channel.sink.add({
      'skip': 'OT_NOTES_HOST must be the path of the published Notes sample dll (OpenTransport.Samples.Notes.dll)',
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

  final requests = StreamQueue<Object?>(channel.stream);
  final process = await Process.start('dotnet', [
    host,
    '--serve',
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
  final lines = StreamQueue<String>(
    stdoutCapture
        .watch(process.stdout)
        .transform(utf8.decoder)
        .transform(const LineSplitter()),
  );
  var restTaken = false;
  try {
    final startup = <String>[];
    try {
      for (var i = 0; i < 3; i++) {
        startup.add(await lines.next.timeout(_startupDeadline));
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
    if (!startup[0].startsWith('url=') ||
        !startup[1].startsWith('sha256=') ||
        startup[2] != 'ready') {
      channel.sink.add({
        'error': 'unexpected host output: $startup\n${stderrCapture.text}',
      });
      return;
    }
    channel.sink.add({
      'baseAddress': startup[0].substring(4),
      'certSha256': startup[1].substring(7),
    });
    restTaken = true;
    final restSub = lines.rest.listen(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    try {
      // The page is done when it sends `stop`.
      await requests.next;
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
      await Future.wait([stdoutCapture.done, stderrCapture.done]);
      final afterStopOverflow =
          stdoutCapture.overflowError ?? stderrCapture.overflowError;
      if (afterStopOverflow != null) {
        channel.sink.add({
          'error':
              '$afterStopOverflow\nstdout: ${stdoutCapture.text}\nstderr: ${stderrCapture.text}',
        });
        return;
      }
      channel.sink.add({'exitCode': code, 'errors': stderrCapture.text});
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      exited = true;
      channel.sink.add({
        'error':
            'the host did not exit within $_exitDeadline of its stdin closing\n'
            'stdout: ${stdoutCapture.text}\nstderr: ${stderrCapture.text}',
      });
    } finally {
      await restSub.cancel();
    }
  } finally {
    if (!exited) {
      process.kill(ProcessSignal.sigkill);
    }
    if (!restTaken) {
      await lines.cancel(immediate: true);
    }
    await stdoutCapture.cancel();
    await stderrCapture.cancel();
    await requests.cancel(immediate: true);
  }
}
