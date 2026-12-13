// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  test(
    'writePush then readPush round-trips the encoded value on both codecs',
    () {
      for (final codec in SessionCodecKind.values) {
        Uint8List? tick;
        expect(
          ProtocolCodec.writeTick(codec, 7, (bytes) => tick = bytes),
          WireReason.none,
        );
        Uint8List? payload;
        expect(
          ProtocolCodec.writePush(
            codec,
            'v1/items/notify',
            tick!,
            (bytes) => payload = bytes,
          ),
          WireReason.none,
        );
        final read = ProtocolCodec.readPush(codec, payload!);
        expect(read.reason, WireReason.none, reason: codec.name);
        expect(read.value!.operation, 'v1/items/notify');
        expect(read.value!.value, tick);
      }
    },
  );

  test('SessionClient.openCall writes OPEN and reads the unary item', () async {
    final harness = SessionHarness.startReady();
    addTearDown(harness.dispose);
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (_) async => 'member',
    );
    addTearDown(client.dispose);
    await client.handshake();
    expect(client.codec, SessionCodecKind.messagePack);
    expect(client.transport, SessionTransportKind.webTransport);
    final stream = await client.openCall(
      Open('v1/items/get/{id}', [OpenParameter('id', UuidSlotValue(itemId))]),
    );
    await stream.write(FrameBytes.encode(SessionFrame.end));
    final message = await SessionFrames.read(stream, client.transport);
    expect(message.frame?.type, FrameType.message);
    final end = await SessionFrames.read(stream, client.transport);
    expect(end.frame?.type, FrameType.end);
  });

  test('SessionClient.openClientChannel reads a PUSH of the hub', () async {
    final harness = SessionHarness.startReady(handler: _NotifyHandler());
    addTearDown(harness.dispose);
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (_) async => 'member',
    );
    addTearDown(client.dispose);
    await client.handshake();
    final channel = await client.openClientChannel('v1/items/client', {
      'v1/items/notify',
    });
    final frame = await channel.read();
    expect(frame.frame?.type, FrameType.push);
    final push = ProtocolCodec.readPush(client.codec, frame.frame!.payload);
    expect(push.reason, WireReason.none);
    expect(push.value!.operation, 'v1/items/notify');
    final end = await channel.read();
    expect(end.frame?.type, FrameType.end);
  });

  test('a PUSH whose operation is not of the hub resets frame-error', () async {
    final harness = SessionHarness.startReady(handler: _NotifyHandler());
    addTearDown(harness.dispose);
    final client = SessionClient(
      transport: harness.duplex.client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        clock: harness.time,
        enableAutoRefresh: false,
      ),
      tokens: (_) async => 'member',
    );
    addTearDown(client.dispose);
    await client.handshake();
    final channel = await client.openClientChannel('v1/items/client', {
      'v1/alerts/alert',
    });
    final frame = await channel.read();
    expect(frame.refused, isTrue);
    expect(frame.frame, isNull);
  });
}

final class _NotifyHandler implements OperationHandler {
  @override
  Future<void> handle(OperationCall operation) async {
    if (operation.operation.key != 'v1/items/client') {
      await operation.writeEnd();
      return;
    }
    Uint8List? tick;
    ProtocolCodec.writeTick(operation.codec, 3, (bytes) => tick = bytes);
    await operation.writePush('v1/items/notify', tick!);
    await operation.writeEnd();
  }
}
