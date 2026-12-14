// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The scenarios `hub-session-only-unary`, `-server-stream`, `-client-stream` and `-needs-a-principal` of
/// `conformance/scenarios/hubs.json` (OT-CAT-061), step by step against the session server on both transports and
/// both codecs. The operations are those of hub `local` of `conformance/scenarios/session.catalog.json`, which list the
/// session pair only: the server serves them like any other operation of a hub.
void main() {
  for (final transport in SessionTransportKind.values) {
    for (final codec in SessionCodecKind.values) {
      group(
        'hubs.json session-only hub operations on ${transport.name} with ${codec.name}',
        () {
          test(
            'hub-session-only-unary: OPEN with its key, END; one MESSAGE, END',
            () async {
              final peer = _LocalHandler();
              final harness = SessionHarness.startReady(
                transport: transport,
                codec: codec,
                handler: peer,
              );
              addTearDown(harness.dispose);
              await harness.handshake();
              final stream = await harness.openOperation('v1/local/latest');
              await harness.writeEnd(stream);
              await _expectTick(harness, stream, 7);
              await _expectEnd(harness, stream);
              expect(harness.server.closeCode, isNull);
              expect(
                peer.received,
                isEmpty,
                reason: 'a unary call sends no MESSAGE',
              );
            },
          );

          test('hub-session-only-server-stream: OPEN with its key, one MESSAGE, END; the messages in order, END', () async {
            final peer = _LocalHandler();
            final harness = SessionHarness.startReady(
              transport: transport,
              codec: codec,
              handler: peer,
            );
            addTearDown(harness.dispose);
            await harness.handshake();
            final stream = await harness.openOperation('v1/local/follow');
            await _writeMessage(
              harness,
              stream,
              (take) =>
                  ProtocolCodec.writeEmpty(harness.duplex.client.codec, take),
            );
            await harness.writeEnd(stream);
            await _expectTick(harness, stream, 1);
            await _expectTick(harness, stream, 2);
            await _expectEnd(harness, stream);
            expect(harness.server.closeCode, isNull);
            Uint8List? empty;
            expect(
              ProtocolCodec.writeEmpty(codec, (bytes) => empty = bytes),
              WireReason.none,
            );
            expect(peer.received, [empty]);
          });

          test('hub-session-only-client-stream: OPEN with its key, the MESSAGEs, END; one MESSAGE, END', () async {
            final peer = _LocalHandler();
            final harness = SessionHarness.startReady(
              transport: transport,
              codec: codec,
              handler: peer,
            );
            addTearDown(harness.dispose);
            await harness.handshake();
            final stream = await harness.openOperation('v1/local/collect');
            for (final count in [1, 2]) {
              await _writeMessage(
                harness,
                stream,
                (take) => ProtocolCodec.writeTick(
                  harness.duplex.client.codec,
                  count,
                  take,
                ),
              );
            }
            await harness.writeEnd(stream);
            await _expectTick(harness, stream, 3);
            await _expectEnd(harness, stream);
            expect(harness.server.closeCode, isNull);
            expect(peer.received, [_tick(codec, 1), _tick(codec, 2)]);
          });

          test('hub-session-only-needs-a-principal: an anonymous session is answered 401 unauthenticated', () async {
            final peer = _LocalHandler();
            final harness = SessionHarness.startReady(
              transport: transport,
              codec: codec,
              allowAnonymous: true,
              handler: peer,
            );
            addTearDown(harness.dispose);
            await harness.writeHello();
            await harness.writeAuthenticate(null);
            expect((await harness.readControl())?.type, FrameType.hello);
            final authenticated = await harness.readControl();
            expect(authenticated?.type, FrameType.authenticated);
            expect(
              harness.readAuthenticated(authenticated!).expiresInMicroseconds,
              3600000000,
            );
            final stream = await harness.openOperation('v1/local/latest');
            await harness.writeEnd(stream);
            final problem = await harness.readStream(stream);
            expect(problem?.type, FrameType.problem);
            final body = harness.readProblem(problem!);
            expect(body.status, 401);
            expect(body.title, 'unauthenticated');
            expect(harness.server.closeCode, isNull);
            expect(
              peer.calls,
              0,
              reason: 'the handler ran for an anonymous call',
            );
          });
        },
      );
    }
  }
}

Future<void> _writeMessage(
  SessionHarness harness,
  DuplexStream stream,
  WireReason Function(void Function(Uint8List bytes) take) write,
) => stream.write(
  FrameBytes.encodePayload(
    FrameType.message,
    harness.duplex.client.codec,
    write,
  ),
);

Future<void> _expectTick(
  SessionHarness harness,
  DuplexStream stream,
  int count,
) async {
  final frame = await harness.readStream(stream);
  expect(frame?.type, FrameType.message);
  expect(frame!.payload, _tick(harness.duplex.client.codec, count));
}

Uint8List _tick(SessionCodecKind codec, int count) {
  Uint8List? bytes;
  expect(
    ProtocolCodec.writeTick(codec, count, (written) => bytes = written),
    WireReason.none,
  );
  return bytes!;
}

Future<void> _expectEnd(SessionHarness harness, DuplexStream stream) async {
  expect((await harness.readStream(stream))?.type, FrameType.end);
}

/// The `app` side of hub `local`: `latest` returns 7, `follow` returns 1 then 2, `collect` returns 3; it keeps the
/// payload of every `MESSAGE` the client sent before `END`.
final class _LocalHandler implements OperationHandler {
  /// The payloads of the request `MESSAGE`s, in order.
  final List<Uint8List> received = [];

  /// How many operations reached the handler.
  int calls = 0;

  @override
  Future<void> handle(OperationCall operation) async {
    calls++;
    while (true) {
      final read = await SessionFrames.read(
        operation.stream,
        operation.transport,
      );
      final frame = read.frame;
      if (frame == null) {
        return;
      }
      if (frame.type == FrameType.end) {
        break;
      }
      expect(frame.type, FrameType.message);
      received.add(frame.payload);
    }
    final counts = switch (operation.operation.key) {
      'v1/local/latest' => [7],
      'v1/local/follow' => [1, 2],
      'v1/local/collect' => [3],
      final other => throw StateError('unexpected operation $other'),
    };
    for (final count in counts) {
      Uint8List? payload;
      final reason = ProtocolCodec.writeTick(
        operation.codec,
        count,
        (bytes) => payload = bytes,
      );
      expect(reason, WireReason.none);
      await operation.writeMessage(payload!);
    }
    await operation.writeEnd();
  }
}
