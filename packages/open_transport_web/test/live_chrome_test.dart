@TestOn('chrome')
@Tags(['live', 'chrome'])
library;

import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:open_transport/open_transport.dart' show MessagePackReader;
import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';
import 'package:web/web.dart' as web;

const _noteId = '5f0c8a1e-2b3d-4c5e-8f9a-0b1c2d3e4f50';

void main() {
  test('handshake and one unary round-trip', () async {
    final config = await _start();
    if (config == null) {
      return;
    }
    final url = browserBaseAddress(configured: config.baseAddress);
    final transport = await connectBrowserSession(
      url: url,
      codec: SessionCodecKind.messagePack,
      serverCertificateHashes: [_hex(config.certSha256)],
    );
    final client = SessionClient(
      transport: transport,
      options: SessionClientOptions(catalogVersion: '1.0'),
      tokens: _tokens(),
    );
    await client.handshake();
    expect(transport.closeCode, isNull);
    expect(client.lifetime, isNotNull);

    await _unary(transport);

    await client.dispose();
    await transport.close(SessionCloseCode.done);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

/// The address of the Notes host and the SHA-256 of its certificate (64 hex digits), from the VM side of this test.
typedef _Config = ({String baseAddress, String certSha256});

/// Starts the host from the VM side (`live_host.dart`) with this page's origin allowed, and returns what it printed, or null
/// after it marked the test skipped (no `dotnet`, no dll, no WebTransport in this browser). The channel stays open until the
/// test ends: closing it stops the host.
Future<_Config?> _start() async {
  if (!web.window.has('WebTransport')) {
    markTestSkipped('WebTransport is not on this browser');
    return null;
  }
  final channel = spawnHybridUri(
    'live_host.dart',
    message: web.window.location.origin,
  );
  final replies = StreamQueue<Object?>(channel.stream);
  final reply = await replies.next as Map<Object?, Object?>;
  final skip = reply['skip'];
  if (skip is String) {
    markTestSkipped(skip);
    await replies.cancel(immediate: true);
    return null;
  }
  final error = reply['error'];
  if (error is String) {
    await replies.cancel(immediate: true);
    fail('the live host did not start: $error');
  }
  addTearDown(() async {
    // The runner kills the VM side when the channel closes: ask it to stop the host, and read how the host ended.
    channel.sink.add('stop');
    final end = await replies.next as Map<Object?, Object?>;
    await channel.sink.close();
    expect(end['error'], isNull);
    expect(end['exitCode'], 0, reason: '${end['errors']}');
  });
  return (
    baseAddress: reply['baseAddress']! as String,
    certSha256: reply['certSha256']! as String,
  );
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
    FrameBytes.encodePayload(
      FrameType.open,
      SessionCodecKind.messagePack,
      (take) => ProtocolCodec.writeOpen(
        SessionCodecKind.messagePack,
        Open('v1/notes/get/{id}', [
          OpenParameter('id', UuidSlotValue(UuidValue.fromString(_noteId))),
        ]),
        take,
      ),
    ),
  );
  // A unary call without a request is `OPEN`, `END` (OT-SES-320). The server reads the client direction to its `END`
  // before the handler runs (OT-SES-321), so a call that sends only the `OPEN` waits for ever.
  await stream.write(FrameBytes.encode(SessionFrame.end));
  await stream.finish();
  final message = await _frame(stream);
  expect(message.type, FrameType.message);
  // The response is the `Note`, `[id, text]` on MessagePack (OT-WIRE-520); the sample's text is the id in text form.
  expect(_note(message.payload), (id: _noteId, text: _noteId));
  final end = await _frame(stream);
  expect(end.type, FrameType.end);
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
