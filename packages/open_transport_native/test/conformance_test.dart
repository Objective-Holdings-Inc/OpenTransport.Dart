@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart'
    show MessagePackReader, MessagePackWriter;
import 'package:open_transport/session.dart';
import 'package:open_transport_native/open_transport_native.dart';
import 'package:open_transport_native/src/native/ffi_transport.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'support/collect_garbage.dart';

/// Idle floor is 30 s (OT-SES-021). Lasting longer shows the keep-alive PINGs.
const _keepAliveSurvival = Duration(seconds: 35);

/// More calls than the 98 operation streams one session may have open at once (OT-SES-951).
const _calls = 300;

const _noteId = '5f0c8a1e-2b3d-4c5e-8f9a-0b1c2d3e4f50';

const _gate =
    'OT_NATIVE_CONFORMANCE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> dart test test/conformance_test.dart';

void main() {
  test(
    'hello, authenticate, unary, refresh, record, channel, close, keep-alive',
    () async {
      final host = await _Host.start();
      final lines = host.lines;
      final errors = host.errors;
      try {
        final transport = await host.connect();
        final client = SessionClient(
          transport: transport,
          options: SessionClientOptions(catalogVersion: '1.0'),
          tokens: _tokens(),
        );
        await client.handshake();
        expect(transport.closeCode, isNull, reason: '$errors');
        expect(client.lifetime, isNotNull, reason: '$errors');

        await _unary(transport);
        final refreshed = await client.refreshAuthentication();
        expect(refreshed, greaterThan(const Duration(seconds: 60)));

        await _record(transport);
        await _channel(transport);
        expect(await _next(lines, errors), 'push=Queued', reason: '$errors');

        await Future<void>.delayed(_keepAliveSurvival);
        expect(transport.closeCode, isNull, reason: '$errors');
        await _unary(transport);

        await client.dispose();
        await transport.close(SessionCloseCode.done);
        expect(await _next(lines, errors), 'closed done', reason: '$errors');
      } finally {
        await host.stop();
      }
    },
    skip: _skipped(),
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'one session carries more calls than the operation cap, and a finished call leaves the handle table (OT-SES-951)',
    () async {
      final host = await _Host.start();
      try {
        final core = FfiNativeTransport.instance;
        final baseline = core.handleCount();
        final transport = await host.connect();
        final client = SessionClient(
          transport: transport,
          options: SessionClientOptions(catalogVersion: '1.0'),
          tokens: _tokens(),
        );
        await client.handshake();

        for (var call = 0; call < _calls; call++) {
          await _unary(transport);
        }

        // The session and its control stream: no finished call is left in the table, and the collector has not run. The
        // FIN of the last call is read in the background, so the table settles as soon as it has arrived.
        await _until(() => core.handleCount() == baseline + 2);
        expect(core.handleCount(), baseline + 2, reason: '${host.errors}');
        await client.dispose();
        await transport.close(SessionCloseCode.done);
      } finally {
        await host.stop();
      }
    },
    skip: _skipped(),
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a dropped session and the streams of a closed session leave the handle table',
    () async {
      final host = await _Host.start();
      try {
        final core = FfiNativeTransport.instance;
        final baseline = core.handleCount();

        final dropped = await _dropped(host);
        expect(core.handleCount(), baseline + 2, reason: '${host.errors}');
        await collectGarbageUntil(
          () => dropped.target == null && core.handleCount() == baseline,
        );
        expect(dropped.target, isNull);
        expect(core.handleCount(), baseline, reason: '${host.errors}');

        final session = await host.connect();
        await session.openStream();
        await session.openStream();
        expect(core.handleCount(), baseline + 4, reason: '${host.errors}');
        await session.close(SessionCloseCode.done);
        expect(core.handleCount(), baseline, reason: '${host.errors}');
      } finally {
        await host.stop();
      }
    },
    skip: _skipped(),
    timeout: const Timeout(Duration(minutes: 1)),
  );
}

/// Connects and returns only a weak reference: the session is dropped without a close.
Future<WeakReference<DuplexSession>> _dropped(_Host host) async =>
    WeakReference(await host.connect());

/// The Notes host in `--serve` mode. It reports the URL it bound and its certificate hash.
final class _Host {
  _Host._(this._process, this.lines, this.errors, this._stderr);

  final Process _process;
  final _Lines lines;
  final StringBuffer errors;
  final StreamSubscription<String> _stderr;
  late final Uri url;
  late final Uint8List hash;

  static Future<_Host> start() async {
    final path = Platform.environment['OT_NOTES_HOST'];
    if (path == null || path.isEmpty || !File(path).existsSync()) {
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
    final process = await Process.start('dotnet', [path, '--serve']);
    final errors = StringBuffer();
    final host = _Host._(
      process,
      _Lines(process.stdout),
      errors,
      process.stderr.transform(utf8.decoder).listen(errors.write),
    );
    final urlLine = await _next(host.lines, host.errors);
    expect(
      urlLine.startsWith('url='),
      isTrue,
      reason: '$urlLine\n${host.errors}',
    );
    host.url = Uri.parse(urlLine.substring(4));
    final hashLine = await _next(host.lines, host.errors);
    expect(
      hashLine.startsWith('sha256='),
      isTrue,
      reason: '$hashLine\n${host.errors}',
    );
    host.hash = _hex(hashLine.substring(7));
    expect(
      await _next(host.lines, host.errors),
      'ready',
      reason: '${host.errors}',
    );
    return host;
  }

  Future<DuplexSession> connect() => connectNativeSession(
    url: url,
    codec: SessionCodecKind.messagePack,
    serverCertificateHashes: [hash],
    headers: const {'origin': 'https://app.example'},
  );

  Future<void> stop() async {
    await lines.close();
    await _stderr.cancel();
    try {
      await _process.stdin.close();
    } on StateError {
      // The pipe is already closed.
    }
    try {
      await _process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      _process.kill();
      await _process.exitCode;
    }
  }
}

String? _skipped() {
  if (Platform.environment['OT_NATIVE_CONFORMANCE'] == '1') {
    return null;
  }
  return 'Set $_gate. This test does not build the host. A skip is not a pass.';
}

AccessTokenProvider _tokens() {
  var issued = 0;
  return (bool _) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final iat = now <= issued ? issued + 1 : now;
    issued = iat;
    final exp = iat + 300000;
    return 'ot-test1|notes-user|https://issuer.example|reader|$iat|$exp|signed';
  };
}

Future<void> _unary(DuplexSession transport) async {
  final stream = await transport.openStream();
  await stream.write(
    _open('v1/notes/get/{id}', [
      OpenParameter('id', UuidSlotValue(UuidValue.fromString(_noteId))),
    ]),
  );
  // A unary without `request` is OPEN, END (OT-SES-320); the host reads to END first (OT-SES-321).
  await stream.write(FrameBytes.encode(SessionFrame.end));
  await stream.finish();
  final message = await _frame(stream);
  expect(message.type, FrameType.message);
  expect(_note(message.payload), (id: _noteId, text: _noteId));
  final end = await _frame(stream);
  expect(end.type, FrameType.end);
}

Future<void> _record(DuplexSession transport) async {
  final stream = await transport.openStream();
  await stream.write(
    _open('v1/notes/open/{id}', [
      const OpenParameter('id', NullSlotValue.instance),
    ]),
  );
  final snapshot = await _frame(stream);
  expect(snapshot.type, FrameType.message);
  final created = _note(snapshot.payload);
  expect(created.text, 'draft');
  await stream.write(_patch('revised'));
  final edited = await _frame(stream);
  expect(edited.type, FrameType.message);
  expect(_note(edited.payload), (id: created.id, text: 'revised'));
  // The client ends its direction with END and finishes it (OT-SES-330). A client END only says it
  // sends no more changes; the host keeps the record streaming (record-hub.json
  // client-end-keeps-watching), so the client stops watching with a reset `cancel` (OT-SES-705).
  await stream.write(FrameBytes.encode(SessionFrame.end));
  await stream.finish();
  await stream.reset(StreamResetCode.cancel);
}

Future<void> _channel(DuplexSession transport) async {
  final stream = await transport.openStream();
  await stream.write(_open('v1/notes/client', const []));
  await stream.write(FrameBytes.encode(SessionFrame.end));
  await stream.finish();
  final push = await _frame(stream);
  expect(push.type, FrameType.push);
  final reader = MessagePackReader(push.payload);
  expect(reader.readArrayHeader(), 2);
  expect(reader.readString(), 'v1/notes/changed');
  expect(reader.readString(), 'ping');
  reader.endContainer();
  expect(reader.finish(), WireReason.none);
}

Uint8List _open(String operation, List<OpenParameter> parameters) =>
    FrameBytes.encodePayload(
      FrameType.open,
      SessionCodecKind.messagePack,
      (take) => ProtocolCodec.writeOpen(
        SessionCodecKind.messagePack,
        Open(operation, parameters),
        take,
      ),
    );

/// A `MESSAGE` of `NotePatch`, `[text]` on MessagePack (OT-WIRE-520).
Uint8List _patch(String text) {
  final writer = MessagePackWriter();
  if (writer.writeArrayHeader(1) != WireReason.none ||
      writer.writeString(text) != WireReason.none) {
    throw StateError('the patch did not encode');
  }
  writer.endContainer();
  return FrameBytes.encode(SessionFrame(FrameType.message, writer.toBytes()));
}

/// A `Note`, `[id, text]` on MessagePack (OT-WIRE-520).
({String id, String text}) _note(Uint8List payload) {
  final reader = MessagePackReader(payload);
  if (!reader.beginObject(2)) {
    throw StateError('the Note was ${reader.reason.name}');
  }
  final id = reader.readUuid();
  final text = reader.readString();
  final reason = reader.reason;
  if (reason != WireReason.none || id == null || text == null) {
    throw StateError('the Note was ${reason.name}');
  }
  reader.endContainer();
  if (reader.finish() != WireReason.none) {
    throw StateError('the Note was ${reader.reason.name}');
  }
  return (id: id.uuid, text: text);
}

Future<SessionFrame> _frame(DuplexStream stream) async {
  final raw = await stream.read();
  if (raw == null) {
    throw StateError('the stream ended');
  }
  final read = FrameCodec.tryRead(
    raw,
    SessionTransportKind.webTransport,
    SessionLimits.messagePayload,
  );
  if (read.reason != FrameReason.none ||
      read.frame == null ||
      read.consumed != raw.length) {
    throw StateError('the frame was ${read.reason.name}');
  }
  return read.frame!;
}

Future<String> _next(_Lines lines, StringBuffer errors) async {
  try {
    return await lines.next().timeout(const Duration(seconds: 20));
  } on TimeoutException {
    fail('the host wrote no line\n$errors');
  }
}

Uint8List _hex(String hex) {
  if (hex.length != 64) {
    throw StateError('sha256 must be 32 bytes');
  }
  final out = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    final byte = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    if (byte == null) {
      throw StateError('sha256 is not hex');
    }
    out[i] = byte;
  }
  return out;
}

/// Stdout lines from the host. One reader, in order.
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

/// Waits, at most 10 s, for [condition] to hold.
Future<void> _until(bool Function() condition) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!condition() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
