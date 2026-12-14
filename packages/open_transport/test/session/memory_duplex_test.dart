// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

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
}
