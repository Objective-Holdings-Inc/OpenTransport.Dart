@TestOn('vm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:test/test.dart';

import 'support/fake_browser.dart';

/// `DuplexStream.whenPeerReset` of the browser stream (issue 98). In a file of its own: `browser_duplex_test.dart` has a
/// test that waits for the garbage collector, which a test that leaves streams behind before it can delay.
void main() {
  late FakeBrowser fake;

  setUp(() {
    fake = FakeBrowser()..selectedProtocol = ProtocolTokens.messagePack;
  });

  tearDown(() {
    fake.completeClose(const BrowserCloseInfo(closeCode: 0, reason: ''));
  });

  test('whenPeerReset completes with the code of a peer reset, and not for a FIN or a local reset (issue 98)', () async {
    final session = await openFake(fake);
    final finished = await session.openStream();
    final fin = fake.created.last;
    var finishedDone = false;
    unawaited(finished.whenPeerReset.then((_) => finishedDone = true));
    final finRead = finished.read();
    fin.completeRead(const BrowserReadResult.end());
    expect(await finRead, isNull);
    await _flush();
    expect(finishedDone, isFalse, reason: 'a FIN is no reset');

    final local = await session.openStream();
    var localDone = false;
    unawaited(local.whenPeerReset.then((_) => localDone = true));
    await local.reset(StreamResetCode.refused);
    await _flush();
    expect(localDone, isFalse, reason: 'this side reset it');

    final reset = await session.openStream();
    final peer = fake.created.last;
    StreamResetCode? seen;
    unawaited(reset.whenPeerReset.then((code) => seen = code));
    final resetRead = reset.read();
    peer.completeRead(const BrowserReadResult.reset(2));
    expect(await resetRead, isNull);
    await _flush();
    expect(seen, StreamResetCode.frameError);
  });

  test('a reset that the caller asked for is not kept as peerReset, and whenPeerReset stays pending (issue 98)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    var completed = false;
    unawaited(stream.whenPeerReset.then((_) => completed = true));
    await stream.reset(StreamResetCode.cancel);
    await _flush();
    expect(stream.peerReset, isNull);
    expect(completed, isFalse);
  });

  test('a stream that ends in the middle of a frame is a refusal of the binding, not a peer reset (issue 98)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    final refusing = fake.created.last;
    var completed = false;
    unawaited(stream.whenPeerReset.then((_) => completed = true));
    final read = stream.read();
    // The stream ends in the middle of a frame (a type byte, no length): the binding resets it `frame-error`.
    refusing
      ..completeRead(BrowserReadResult.data(Uint8List.fromList(const [0x11])))
      ..completeRead(const BrowserReadResult.end());
    expect(await read, isNull);
    await _flush();
    expect(stream.refusal, StreamResetCode.frameError);
    expect(stream.peerReset, isNull);
    expect(completed, isFalse);
    expect(
      (await SessionFrames.read(
        stream,
        SessionTransportKind.webTransport,
      )).refused,
      isTrue,
    );
  });

  test('a stream that the caller reset is no refusal, whatever the pending read meets (issue 98)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    final reading = fake.created.last;
    final read = stream.read();
    reading.completeRead(
      BrowserReadResult.data(Uint8List.fromList(const [0x11])),
    );
    await _flush();
    await stream.reset(StreamResetCode.cancel);
    expect(await read, isNull);
    await _flush();
    expect(stream.refusal, isNull, reason: 'the reset was the caller\'s');
    expect(stream.peerReset, isNull);
  });

  test('a failure of the abort that is not the transport having ended the writer reaches the caller (issue 98)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    fake.created.last.abortWriterError = StateError('the writer failed');
    await expectLater(stream.reset(StreamResetCode.cancel), throwsStateError);
  });

  test('a reset whose abort and cancel both fail reports both failures, and a single failure is itself (issue 98)', () async {
    final session = await openFake(fake);
    final both = await session.openStream();
    fake.created.last
      ..abortWriterError = StateError('the writer failed')
      ..cancelReaderError = StateError('the reader failed');
    await expectLater(
      both.reset(StreamResetCode.cancel),
      throwsA(
        isA<ParallelWaitError<Object?, Object?>>().having(
          (e) => (e.errors! as List<Object?>)
              .whereType<AsyncError>()
              .map((a) => (a.error as StateError).message)
              .toList(),
          'the messages',
          ['the writer failed', 'the reader failed'],
        ),
      ),
    );
    final single = await session.openStream();
    fake.created.last.cancelReaderError = StateError('the reader failed');
    await expectLater(
      single.reset(StreamResetCode.cancel),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'the reader failed',
        ),
      ),
    );
    expect(fake.created.last.writerAbortCode, StreamResetCode.cancel.wire);
  });

  test('a stream opened as the session closes is still aborted when the cancel of its reader fails (issue 98)', () async {
    final session = await openFake(fake);
    fake.holdCreate = true;
    final opening = session.openStream();
    await _flush();
    await session.close(SessionCloseCode.done);
    fake
      ..holdCreate = false
      ..nextCancelReaderError = StateError('the reader failed')
      ..createHeld!.complete();
    await expectLater(
      opening,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'the reader failed',
        ),
      ),
    );
    // The writer of the stream that the closed session cannot use is aborted, whatever the reader did.
    expect(fake.created.last.writerAbortCode, StreamResetCode.refused.wire);
  });

  test('a read that fails with something that is not the transport ending reaches the reader, it does not hang (issue 98)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    fake.created.last.readError = StateError('the reader broke');
    await expectLater(
      stream.read().timeout(const Duration(seconds: 5)),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'the reader broke',
        ),
      ),
    );
  });

  test('close reports the failure of a stream that cannot tear down as itself, two as both, and still closes the session (issue 98)', () async {
    final session = await openFake(fake);
    await session.openStream();
    fake.created.last.cancelReaderError = StateError('the reader failed');
    await expectLater(
      session.close(SessionCloseCode.done),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'the reader failed',
        ),
      ),
    );
    expect(session.closeCode, SessionCloseCode.done);
    expect(fake.closes.single.$1, SessionCloseCode.done.wire);

    final second = FakeBrowser()..selectedProtocol = ProtocolTokens.messagePack;
    final other = await openFake(second);
    await other.openStream();
    second.created.first.cancelReaderError = StateError('the control failed');
    second.created.last.cancelReaderError = StateError('the stream failed');
    await expectLater(
      other.close(SessionCloseCode.done),
      throwsA(
        isA<ParallelWaitError<Object?, Object?>>().having(
          (e) => (e.errors! as List<Object?>)
              .whereType<AsyncError>()
              .map((a) => (a.error as StateError).message)
              .toList(),
          'the messages',
          ['the control failed', 'the stream failed'],
        ),
      ),
    );
    expect(other.closeCode, SessionCloseCode.done);
  });

  test('a write that fails because the peer stopped the stream records the peer reset, as a read does (OT-SES-201)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    StreamResetCode? seen;
    unawaited(stream.whenPeerReset.then((code) => seen = code));
    fake.created.last.writeError = const BrowserStreamResetException(2);
    await expectLater(
      stream.write(Uint8List.fromList(const [0x12, 0x00])),
      throwsStateError,
    );
    await _flush();
    expect(stream.peerReset, StreamResetCode.frameError);
    expect(seen, StreamResetCode.frameError);
    expect(stream.refusal, isNull);
  });

  test('a write that fails after this side reset the stream is no peer reset (the reset the writer stored is ours)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    await stream.reset(StreamResetCode.cancel);
    fake.created.last.writeError = BrowserStreamResetException(
      StreamResetCode.cancel.wire,
    );
    await expectLater(
      stream.write(Uint8List.fromList(const [0x12, 0x00])),
      throwsStateError,
    );
    expect(stream.peerReset, isNull);
  });

  test('a control write that fails because the server stopped the control stream closes the session protocol-violation (OT-SES-201)', () async {
    final session = await openFake(fake);
    final client = SessionClient(
      transport: session,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        enableAutoRefresh: false,
      ),
      tokens: _tokens(),
    );
    addTearDown(client.dispose);
    await _handshake(fake, client);
    fake.created.first.writeError = const BrowserStreamResetException(2);
    await expectLater(
      client.refreshAuthentication(),
      throwsA(isA<SessionCancelled>()),
    );
    expect(client.closeCode, SessionCloseCode.protocolViolation);
    expect(fake.closes.single.$1, SessionCloseCode.protocolViolation.wire);
  });

  test('a control write that fails for another reason is a lost connection: going-away, no close code (OT-SES-264)', () async {
    final session = await openFake(fake);
    final client = SessionClient(
      transport: session,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        enableAutoRefresh: false,
      ),
      tokens: _tokens(),
    );
    addTearDown(client.dispose);
    await _handshake(fake, client);
    fake.created.first.writeError = StateError('the writer failed');
    await expectLater(
      client.refreshAuthentication(),
      throwsA(isA<SessionCancelled>()),
    );
    expect(client.closeCode, SessionCloseCode.goingAway);
    expect(fake.closes.single, (0, ''), reason: 'a close with no code');
  });

  test(
    'a write that fails for another reason is that failure, and no peer reset',
    () async {
      final session = await openFake(fake);
      final stream = await session.openStream();
      fake.created.last.writeError = ArgumentError('the writer failed');
      await expectLater(
        stream.write(Uint8List.fromList(const [0x12, 0x00])),
        throwsArgumentError,
      );
      expect(stream.peerReset, isNull);
    },
  );

  test('a stream that a peer resets has no refusal (issue 98)', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    final read = stream.read();
    fake.created.last.completeRead(const BrowserReadResult.reset(2));
    expect(await read, isNull);
    expect(stream.peerReset, StreamResetCode.frameError);
    expect(stream.refusal, isNull);
  });
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

AccessTokenProvider _tokens() {
  var asked = 0;
  return (_) async => asked++ == 0 ? 'member' : 'member-renewed';
}

/// Runs the handshake of [client] against the control stream of [fake]: the server's `HELLO` and `AUTHENTICATED` are
/// already in its inbound queue.
Future<void> _handshake(FakeBrowser fake, SessionClient client) async {
  final control = fake.created.first;
  control.inbound
    ..add(
      BrowserReadResult.data(
        FrameBytes.encodePayload(
          FrameType.hello,
          SessionCodecKind.messagePack,
          (take) => ProtocolCodec.writeHello(
            SessionCodecKind.messagePack,
            const Hello('2.1'),
            take,
          ),
        ),
      ),
    )
    ..add(
      BrowserReadResult.data(
        FrameBytes.encodePayload(
          FrameType.authenticated,
          SessionCodecKind.messagePack,
          (take) => ProtocolCodec.writeAuthenticated(
            SessionCodecKind.messagePack,
            const Authenticated(300000000),
            take,
          ),
        ),
      ),
    );
  await client.handshake();
}
