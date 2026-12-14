// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The scenarios `hub-session-only-unary`, `hub-session-only-server-stream` and `hub-session-only-client-stream` of
// `conformance/scenarios/hubs.json` (OT-CAT-061) through the generated client of hub `local` of the spec's scenario
// catalog, against a scripted peer on the in-memory session: the client sends `OPEN` with the composed path and no
// parameters, the frames of its shape and `END`, and reads the result. Both transports and both codecs.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import '../../open_transport/test/session/support/harness.dart';
import 'fixtures/out/session_scenarios/session_scenarios.dart';

void main() {
  for (final transport in SessionTransportKind.values) {
    for (final codec in SessionCodecKind.values) {
      group(
        'hubs.json session-only hub operations on ${transport.name} with ${codec.name}',
        () {
          test(
            'hub-session-only-unary: OPEN with its key, END; one MESSAGE, END',
            () async {
              final peer = _Peer(replies: const [Tick(count: 7)]);
              final local = await _start(peer, transport, codec);
              expect(await local.latest(), const Tick(count: 7));
              expect(peer.opened, ['v1/local/latest']);
              expect(peer.parameters, [0]);
              expect(peer.received, isEmpty);
            },
          );

          test('hub-session-only-server-stream: OPEN with its key, one MESSAGE, END; the messages in order, END', () async {
            final peer = _Peer(replies: const [Tick(count: 1), Tick(count: 2)]);
            final local = await _start(peer, transport, codec);
            expect(await local.follow(const Empty()).toList(), const [
              Tick(count: 1),
              Tick(count: 2),
            ]);
            expect(peer.opened, ['v1/local/follow']);
            expect(peer.parameters, [0]);
            expect(peer.received, [const Empty()]);
          });

          test('hub-session-only-client-stream: OPEN with its key, the MESSAGEs, END; one MESSAGE, END', () async {
            final peer = _Peer(replies: const [Tick(count: 3)]);
            final local = await _start(peer, transport, codec);
            expect(
              await local.collect(
                Stream.fromIterable(const [Tick(count: 1), Tick(count: 2)]),
              ),
              const Tick(count: 3),
            );
            expect(peer.opened, ['v1/local/collect']);
            expect(peer.parameters, [0]);
            expect(peer.received, [const Tick(count: 1), const Tick(count: 2)]);
          });
        },
      );
    }
  }
}

Future<LocalHubClient> _start(
  _Peer peer,
  SessionTransportKind transport,
  SessionCodecKind codec,
) async {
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
  return LocalHubClient(session);
}

/// The `app` side of the scenarios: it notes the `OPEN` and every frame the client sends before `END`, then replies.
final class _Peer implements OperationHandler {
  _Peer({required this.replies});

  /// The `MESSAGE`s the peer writes before `END`.
  final List<Tick> replies;

  /// The key of every `OPEN`.
  final List<String> opened = [];

  /// The number of parameters of every `OPEN`.
  final List<int> parameters = [];

  /// The request frames of the client, in order, decoded.
  final List<Object> received = [];

  @override
  Future<void> handle(OperationCall operation) async {
    opened.add(operation.operation.key);
    parameters.add(operation.open.parameters.length);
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
      received.add(
        operation.operation.shape == CallShape.serverStream
            ? _decodeEmpty(operation.codec, frame.payload)
            : _decodeTick(operation.codec, frame.payload),
      );
    }
    for (final reply in replies) {
      await operation.writeMessage(_encodeTick(operation.codec, reply));
    }
    await operation.writeEnd();
  }
}

Uint8List _encodeTick(SessionCodecKind codec, Tick value) {
  switch (codec) {
    case SessionCodecKind.json:
      final w = JsonWriter();
      expect(TickCodec.writeJson(w, value), WireReason.none);
      return w.toBytes();
    case SessionCodecKind.messagePack:
      final w = MessagePackWriter();
      expect(TickCodec.writeMessagePack(w, value), WireReason.none);
      return w.toBytes();
  }
}

Tick _decodeTick(SessionCodecKind codec, Uint8List bytes) {
  final value = switch (codec) {
    SessionCodecKind.json => TickCodec.readJson(JsonReader(bytes)),
    SessionCodecKind.messagePack => TickCodec.readMessagePack(
      MessagePackReader(bytes),
    ),
  };
  return value ?? (throw StateError('Tick did not decode'));
}

Empty _decodeEmpty(SessionCodecKind codec, Uint8List bytes) {
  final value = switch (codec) {
    SessionCodecKind.json => EmptyCodec.readJson(JsonReader(bytes)),
    SessionCodecKind.messagePack => EmptyCodec.readMessagePack(
      MessagePackReader(bytes),
    ),
  };
  return value ?? (throw StateError('Empty did not decode'));
}
