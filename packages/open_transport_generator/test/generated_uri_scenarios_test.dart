// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The five `uri-*` scenarios of `conformance/scenarios/operations.json` (OT-WIRE-420 to 422, design lock C18).
// `uri-round-trip` (subject: client) goes through the generated client of the spec's scenario catalog against a
// scripted peer on the in-memory session, on both transports and both codecs: the text goes out and comes back as it
// was written. The four scenarios whose subject is a server (`uri-relative-reference`, `uri-with-a-space`,
// `uri-wrong-type`, `uri-null-in-a-non-nullable-member`) judge the answer of a server to a request it reads: this
// library has no typed server (the session server hands the bytes to a handler), so they are classified out of scope in
// `open_transport/test/session/conformance_test.dart`. What this file checks for them is the reason the generated
// reader of `Link` gives for the request message of each, on both wires, which is what the answer of a typed server
// would name (`400 invalid-data` and that reason). It is not a walk of the scenarios.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import '../../open_transport/test/session/support/harness.dart';
import 'fixtures/out/session_scenarios/session_scenarios.dart';

void main() {
  for (final transport in SessionTransportKind.values) {
    for (final codec in SessionCodecKind.values) {
      test(
        'uri-round-trip on ${transport.name} with ${codec.name}: no normalization on either leg',
        () async {
          final peer = _Peer(
            Link(
              label: 'docs',
              mirror: UriValue.parse('https://example.com'),
              target: UriValue.parse('HTTP://EXAMPLE.com/a%7E'),
            ),
          );
          final harness = SessionHarness.startReady(
            transport: transport,
            codec: codec,
            handler: peer,
          );
          addTearDown(harness.dispose);
          final session = SessionClient(
            transport: harness.duplex.client,
            options: SessionClientOptions(
              catalogVersion: '2.1',
              clock: harness.time,
              enableAutoRefresh: false,
            ),
            tokens: (_) async => 'member',
          );
          addTearDown(session.dispose);
          await session.handshake();

          final result = await ItemsHubClient(session).link(
            Link(
              label: 'docs',
              mirror: null,
              target: UriValue.parse('HTTP://EXAMPLE.com/a%7e'),
            ),
          );

          expect(peer.received!.target.text, 'HTTP://EXAMPLE.com/a%7e');
          expect(peer.received!.mirror, isNull);
          expect(result.mirror!.text, 'https://example.com');
          expect(result.target.text, 'HTTP://EXAMPLE.com/a%7E');
        },
      );
    }
  }

  group('the request of each server-subject uri scenario: the reason the generated reader gives', () {
    // The `message` value of each scenario, as JSON text and as the MessagePack array of the type (OT-WIRE-520).
    final cases = <(String, String, List<int>, WireReason)>[
      (
        'uri-relative-reference',
        '{"label":"docs","mirror":null,"target":"/a/b"}',
        _link(target: _str('/a/b')),
        WireReason.nonCanonicalText,
      ),
      (
        'uri-with-a-space',
        '{"label":"docs","mirror":"https://example.com/a b","target":"https://example.com/"}',
        _link(mirror: _str('https://example.com/a b')),
        WireReason.nonCanonicalText,
      ),
      (
        'uri-wrong-type',
        '{"label":"docs","mirror":null,"target":7}',
        _link(target: [0x07]),
        WireReason.wrongType,
      ),
      (
        'uri-null-in-a-non-nullable-member',
        '{"label":"docs","mirror":null,"target":null}',
        _link(target: [0xc0]),
        WireReason.nullNotAllowed,
      ),
    ];
    for (final (id, json, pack, reason) in cases) {
      test('$id: ${reason.code} on JSON and MessagePack', () {
        final jsonReader = JsonReader(Uint8List.fromList(utf8.encode(json)));
        expect(LinkCodec.readJson(jsonReader), isNull);
        expect(jsonReader.reason, reason);
        final packReader = MessagePackReader(Uint8List.fromList(pack));
        expect(LinkCodec.readMessagePack(packReader), isNull);
        expect(packReader.reason, reason);
      });
    }
  });
}

/// The MessagePack `str` of an ASCII [text] shorter than 256 bytes.
List<int> _str(String text) => [
  if (text.length < 32) 0xa0 + text.length else ...[0xd9, text.length],
  ...ascii.encode(text),
];

/// The array of a `Link`: `label` is `docs`, `mirror` nil and `target` a valid text unless given.
List<int> _link({List<int>? mirror, List<int>? target}) => [
  0x93,
  ..._str('docs'),
  ...(mirror ?? [0xc0]),
  ...(target ?? _str('https://example.com/')),
];

/// The `app` side of `uri-round-trip`: it keeps the request it read and answers with [reply].
final class _Peer implements OperationHandler {
  _Peer(this.reply);

  final Link reply;

  /// The request of the client, decoded by the generated reader.
  Link? received;

  @override
  Future<void> handle(OperationCall operation) async {
    expect(operation.operation.key, 'v1/items/link');
    while (true) {
      final read = await SessionFrames.read(
        operation.stream,
        operation.transport,
      );
      final frame = read.frame;
      if (frame == null || frame.type == FrameType.end) {
        break;
      }
      expect(frame.type, FrameType.message);
      received = switch (operation.codec) {
        SessionCodecKind.json => LinkCodec.readJson(JsonReader(frame.payload)),
        SessionCodecKind.messagePack => LinkCodec.readMessagePack(
          MessagePackReader(frame.payload),
        ),
      };
    }
    final Uint8List bytes;
    switch (operation.codec) {
      case SessionCodecKind.json:
        final w = JsonWriter();
        expect(LinkCodec.writeJson(w, reply), WireReason.none);
        bytes = w.toBytes();
      case SessionCodecKind.messagePack:
        final w = MessagePackWriter();
        expect(LinkCodec.writeMessagePack(w, reply), WireReason.none);
        bytes = w.toBytes();
    }
    await operation.writeMessage(bytes);
    await operation.writeEnd();
  }
}
