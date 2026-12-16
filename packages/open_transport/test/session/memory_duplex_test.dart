@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

void main() {
  test(
    'finish ends this direction only: the finishing side still reads the peer',
    () async {
      final pair = MemoryDuplexPair();
      final client = await pair.client.openStream();
      final server = await pair.server.acceptStreams().first;

      await server.write(Uint8List.fromList([1]));
      await server.finish();
      expect(await client.read(), [1]);
      expect(await client.read(), isNull);

      await client.write(Uint8List.fromList([2]));
      expect(await server.read(), [2]);
      await client.finish();
      expect(await server.read(), isNull);
    },
  );

  test('reset ends both directions', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;

    await client.reset(StreamResetCode.cancel);
    expect(await server.read(), isNull);
    expect(server.peerReset, StreamResetCode.cancel);
    expect(await client.read(), isNull);
  });

  test('a failing abandon removes its waiter so a queued write wakes on the next read', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;

    for (var i = 0; i < MemoryDuplexPair.streamFrameCapacity; i++) {
      await server.write(Uint8List.fromList([i]));
    }
    final failing = Completer<void>();
    final abandoned = server.write(
      Uint8List.fromList([99]),
      abandon: failing.future,
    );
    final next = server.write(Uint8List.fromList([100]));
    failing.completeError(StateError('boom'));
    await expectLater(abandoned, throwsStateError);

    expect(await client.read(), [0]);
    await next.timeout(const Duration(seconds: 2));
  });
}
