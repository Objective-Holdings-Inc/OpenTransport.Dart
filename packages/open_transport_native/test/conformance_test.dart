@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_native/open_transport_native.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

/// Idle floor is 30 s (OT-SES-021). Lasting longer shows the keep-alive PINGs.
const _keepAliveSurvival = Duration(seconds: 35);

const _noteId = '5f0c8a1e-2b3d-4c5e-8f9a-0b1c2d3e4f50';

const _gate =
    'OT_NATIVE_CONFORMANCE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> dart test test/conformance_test.dart';

void main() {
  test(
    'hello, authenticate, unary, refresh, record, channel, close, keep-alive',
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

      final process = await Process.start('dotnet', [host, '--serve']);
      final errors = StringBuffer();
      final stderr = process.stderr
          .transform(utf8.decoder)
          .listen(errors.write);
      final lines = _Lines(process.stdout);
      try {
        final urlLine = await _next(lines, errors);
        expect(urlLine.startsWith('url='), isTrue, reason: '$urlLine\n$errors');
        final url = Uri.parse(urlLine.substring(4));
        final hashLine = await _next(lines, errors);
        expect(
          hashLine.startsWith('sha256='),
          isTrue,
          reason: '$hashLine\n$errors',
        );
        final hash = _hex(hashLine.substring(7));
        expect(await _next(lines, errors), 'ready', reason: '$errors');

        final transport = await connectNativeSession(
          url: url,
          codec: SessionCodecKind.messagePack,
          serverCertificateHashes: [hash],
          headers: const {'origin': 'https://app.example'},
        );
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
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

String? _skipped() {
  if (Platform.environment['OT_NATIVE_CONFORMANCE'] == '1') {
    return null;
  }
  return 'Set $_gate. This test does not build the host.';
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
  final message = await _frame(stream);
  expect(message.type, FrameType.message);
  expect(_text(message.payload), _noteId);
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
  expect(_text(snapshot.payload), 'draft');
  await stream.write(_message('revised'));
  final edited = await _frame(stream);
  expect(edited.type, FrameType.message);
  expect(_text(edited.payload), 'revised');
}

Future<void> _channel(DuplexSession transport) async {
  final stream = await transport.openStream();
  await stream.write(_open('v1/notes/client', const []));
  await stream.write(FrameBytes.encode(SessionFrame.end));
  final push = await _frame(stream);
  expect(push.type, FrameType.push);
  final cursor = _Cursor(push.payload)..array2();
  expect(cursor.string(), 'v1/notes/changed');
  expect(cursor.string(), 'ping');
  cursor.end();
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

Uint8List _message(String text) =>
    FrameBytes.encode(SessionFrame(FrameType.message, _fixstr(text)));

Uint8List _fixstr(String text) {
  final encoded = utf8.encode(text);
  if (encoded.length > 31) {
    throw StateError('the note text is not a fixstr');
  }
  final out = Uint8List(encoded.length + 1);
  out[0] = 0xA0 | encoded.length;
  out.setRange(1, out.length, encoded);
  return out;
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

String _text(Uint8List payload) {
  final cursor = _Cursor(payload);
  final text = cursor.string();
  cursor.end();
  return text;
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

/// A strict MessagePack cursor for the two shapes this test reads.
final class _Cursor {
  _Cursor(this._bytes);

  final Uint8List _bytes;
  var _index = 0;

  void array2() {
    if (_take() != 0x92) {
      throw StateError('the push is not a two-member array');
    }
  }

  String string() {
    final tag = _take();
    final int length;
    if (tag >= 0xA0 && tag <= 0xBF) {
      length = tag & 0x1F;
    } else if (tag == 0xD9) {
      length = _take();
    } else {
      throw StateError('the value is not a short string');
    }
    if (_index + length > _bytes.length) {
      throw StateError('the string is cut');
    }
    final text = utf8.decode(_bytes.sublist(_index, _index + length));
    _index += length;
    return text;
  }

  void end() {
    if (_index != _bytes.length) {
      throw StateError('the payload has trailing bytes');
    }
  }

  int _take() {
    if (_index >= _bytes.length) {
      throw StateError('the payload ended early');
    }
    final byte = _bytes[_index];
    _index += 1;
    return byte;
  }
}
