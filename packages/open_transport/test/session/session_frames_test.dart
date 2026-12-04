// SessionFrames.read distinguishes a clean finish, a codec refusal, and a peer reset.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

void main() {
  test('a clean finish is not a peer reset and is not a refusal', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;
    await server.finish();
    final read = await SessionFrames.read(client, pair.transport);
    expect(read.frame, isNull);
    expect(read.refused, isFalse);
    expect(read.peerReset, isNull);
  });

  test('a peer reset surfaces the code and is not a clean finish', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    final server = await pair.server.acceptStreams().first;
    await server.reset(StreamResetCode.refused);
    final read = await SessionFrames.read(client, pair.transport);
    expect(read.frame, isNull);
    expect(read.refused, isFalse);
    expect(read.peerReset, StreamResetCode.refused);
  });

  test(
    'a refused frame resets frame-error and is not a clean finish',
    () async {
      final pair = MemoryDuplexPair();
      final client = await pair.client.openStream();
      final server = await pair.server.acceptStreams().first;
      await server.write(Uint8List.fromList(const [0xff]));
      final read = await SessionFrames.read(client, pair.transport);
      expect(read.frame, isNull);
      expect(read.refused, isTrue);
      expect(read.peerReset, isNull);
      expect(server.peerReset, StreamResetCode.frameError);
    },
  );
}
