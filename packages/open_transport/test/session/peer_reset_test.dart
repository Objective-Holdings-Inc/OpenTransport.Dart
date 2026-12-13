// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// `DuplexStream.whenPeerReset` on the in-memory pair: it completes when the peer resets the stream, whenever that
/// happens, and never for a finish (issue 98).
void main() {
  for (final code in [
    StreamResetCode.cancel,
    StreamResetCode.tooLarge,
    StreamResetCode.frameError,
  ]) {
    test(
      'the peer resetting with ${code.name} completes whenPeerReset with it',
      () async {
        final pair = MemoryDuplexPair();
        final client = await pair.client.openStream();
        final server = await pair.server.acceptStreams().first;
        final reset = server.whenPeerReset;
        expect(server.peerReset, isNull);
        await client.reset(code);
        expect(await reset.timeout(const Duration(seconds: 2)), code);
        expect(server.peerReset, code);
      },
    );
  }

  test('a reset after the peer finished its direction and this side read to its end still completes it', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;
    await client.finish();
    expect(await server.read(), isNull);
    var completed = false;
    unawaited(server.whenPeerReset.then((_) => completed = true));
    await pump();
    expect(completed, isFalse, reason: 'the peer finished: that is no reset');
    await client.reset(StreamResetCode.cancel);
    expect(
      await server.whenPeerReset.timeout(const Duration(seconds: 2)),
      StreamResetCode.cancel,
    );
  });

  test('finishing, on both sides, never completes whenPeerReset', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;
    var clientSide = false;
    var serverSide = false;
    unawaited(client.whenPeerReset.then((_) => clientSide = true));
    unawaited(server.whenPeerReset.then((_) => serverSide = true));
    await client.finish();
    await server.finish();
    await pump();
    expect(clientSide, isFalse);
    expect(serverSide, isFalse);
  });

  test(
    'a stream that resets itself does not complete its own whenPeerReset',
    () async {
      final pair = MemoryDuplexPair();
      final client = await pair.client.openStream();
      await pair.server.acceptStreams().first;
      var own = false;
      unawaited(client.whenPeerReset.then((_) => own = true));
      await client.reset(StreamResetCode.cancel);
      await pump();
      expect(own, isFalse);
    },
  );

  for (final transport in SessionTransportKind.values) {
    test(
      'a reset by the client cancels the call, whatever its shape, on ${transport.name} (OT-SES-501)',
      () async {
        final handler = _CancelWatcher();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/watch/{id}', [
          OpenParameter('id', UuidSlotValue(itemId)),
        ]);
        await handler.entered.future.timeout(const Duration(seconds: 2));
        expect(handler.call!.isCancelled, isFalse);
        await stream.reset(StreamResetCode.cancel);
        await handler.call!.cancellation.timeout(const Duration(seconds: 2));
      },
    );
  }
}

/// A handler that keeps the call and does nothing until it is cancelled.
final class _CancelWatcher implements OperationHandler {
  final Completer<void> entered = Completer<void>();
  OperationCall? call;

  @override
  Future<void> handle(OperationCall operation) async {
    call = operation;
    entered.complete();
    await operation.cancellation;
  }
}
