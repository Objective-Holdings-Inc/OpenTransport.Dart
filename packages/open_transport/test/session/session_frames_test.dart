// SessionFrames.read distinguishes a clean finish, a codec refusal, and a peer reset.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/forwarding_session.dart';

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

  test(
    'a frame above the message limit resets too-large, not frame-error',
    () async {
      final pair = MemoryDuplexPair();
      final client = await pair.client.openStream();
      final server = await pair.server.acceptStreams().first;
      await server.write(
        FrameBytes.encode(
          SessionFrame(
            FrameType.message,
            Uint8List(SessionLimits.messagePayload + 1),
          ),
        ),
      );
      final read = await SessionFrames.read(client, pair.transport);
      expect(read.frame, isNull);
      expect(read.refused, isTrue);
      expect(server.peerReset, StreamResetCode.tooLarge);
    },
  );

  test('a stream that its binding refused is a refusal for the reader, not a clean finish and not a peer reset (issue 98)', () async {
    final pair = MemoryDuplexPair();
    final client = await pair.client.openStream();
    await pair.server.acceptStreams().first;
    final refused = _RefusedStream(client, StreamResetCode.tooLarge);
    final read = await SessionFrames.read(
      refused,
      SessionTransportKind.webTransport,
    );
    expect(read.refused, isTrue);
    expect(read.peerReset, isNull);
    expect(read.frame, isNull);
  });
}

/// A stream whose read ended null after its binding refused a frame with the given code.
final class _RefusedStream extends ForwardingDuplexStream {
  _RefusedStream(super.inner, this._code);

  final StreamResetCode _code;

  @override
  Future<Uint8List?> read() async => null;

  @override
  StreamResetCode? get refusal => _code;
}
