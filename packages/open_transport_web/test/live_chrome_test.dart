// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('chrome')
@Tags(['live', 'chrome'])
library;

import 'dart:convert';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';
import 'package:web/web.dart' as web;

/// Injected connect URI. Empty when the driver did not dart-define it.
const _baseAddress = String.fromEnvironment('OT_BASE_ADDRESS');

/// Injected SHA-256 of the server certificate, 64 hex chars.
const _certSha256 = String.fromEnvironment('OT_CERT_SHA256');

const _noteId = '5f0c8a1e-2b3d-4c5e-8f9a-0b1c2d3e4f50';

void main() {
  test(
    'handshake and one unary round-trip',
    () async {
      final url = Uri.parse(_baseAddress);
      final transport = await connectBrowserSession(
        url: url,
        codec: SessionCodecKind.messagePack,
        serverCertificateHashes: [_hex(_certSha256)],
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
    },
    skip: _skip(),
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

String? _skip() {
  if (_baseAddress.isEmpty || _certSha256.isEmpty) {
    return 'Inject OT_BASE_ADDRESS and OT_CERT_SHA256 (dart-define). '
        'Notes --serve Origin is https://app.example; a dart test Chrome page '
        'cannot send that Origin, so Notes 403s the CONNECT. Use a host that '
        'allows the page origin, or skip live.';
  }
  if (!web.window.has('WebTransport')) {
    return 'WebTransport is not on this browser';
  }
  return null;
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
  final message = await _frame(stream);
  expect(message.type, FrameType.message);
  expect(_text(message.payload), _noteId);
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

String _text(Uint8List payload) {
  final tag = payload[0];
  final int length;
  var index = 1;
  if (tag >= 0xA0 && tag <= 0xBF) {
    length = tag & 0x1F;
  } else if (tag == 0xD9) {
    length = payload[1];
    index = 2;
  } else {
    throw StateError('the value is not a short string');
  }
  return utf8.decode(payload.sublist(index, index + length));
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
