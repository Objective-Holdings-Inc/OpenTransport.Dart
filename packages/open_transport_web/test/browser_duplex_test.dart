@TestOn('vm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:test/test.dart';

import 'support/fake_browser.dart';

void main() {
  late FakeBrowser fake;

  setUp(() {
    fake = FakeBrowser()..selectedProtocol = ProtocolTokens.messagePack;
  });

  tearDown(() {
    fake.completeClose(const BrowserCloseInfo(closeCode: 0, reason: ''));
  });

  test('connectBrowserSession on the VM throws', () async {
    await expectLater(
      connectBrowserSession(
        url: Uri.parse('https://example.com/session'),
        codec: SessionCodecKind.messagePack,
      ),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('control is the first createBidirectionalStream', () async {
    final session = await openFake(fake);
    expect(fake.created, hasLength(1));
    expect(session.control, isA<DuplexStream>());
    expect(session.transport, SessionTransportKind.webTransport);
    expect(session.codec, SessionCodecKind.messagePack);
    await session.openStream();
    expect(fake.created, hasLength(2));
  });

  test(
    'sendDatagram closes as a protocol violation and delivers none',
    () async {
      final session = await openFake(fake);
      await session.sendDatagram(Uint8List.fromList(const [1, 2]));
      expect(session.closeCode, SessionCloseCode.protocolViolation);
      expect(fake.closes.single.$1, SessionCloseCode.protocolViolation.wire);
      expect(fake.closes.single.$2, SessionCloseCode.protocolViolation.reason);
      expect(await session.datagrams.isEmpty, isTrue);
      expect(await session.acceptStreams().isEmpty, isTrue);
    },
  );

  test('an incoming datagram closes as a protocol violation', () async {
    final session = await openFake(fake);
    fake.datagramsIn.add(null);
    await _flush();
    expect(session.closeCode, SessionCloseCode.protocolViolation);
    expect(await session.datagrams.isEmpty, isTrue);
  });

  test('a server-opened stream closes as a protocol violation', () async {
    final session = await openFake(fake);
    fake.incomingBidi.add(null);
    await _flush();
    expect(session.closeCode, SessionCloseCode.protocolViolation);
  });

  test('close sends the code and its name', () async {
    final session = await openFake(fake);
    await session.close(SessionCloseCode.done);
    expect(fake.closes.single.$1, SessionCloseCode.done.wire);
    expect(fake.closes.single.$2, 'done');
    expect(session.closeCode, SessionCloseCode.done);
  });

  test('loseConnection closes the browser transport with code 0 and no reason, so no session close code is written (OT-SES-264)', () async {
    final session = await openFake(fake);
    final pending = session.control.read();
    expect(session, isA<LostConnection>());
    final lost = session as LostConnection..loseConnection();
    expect(session.closeCode, SessionCloseCode.goingAway);
    expect(fake.closes, [(0, '')]);
    await session.whenClosed;
    expect(await pending, isNull);
    lost.loseConnection();
    await session.close(SessionCloseCode.done);
    expect(fake.closes, hasLength(1));
    expect(session.closeCode, SessionCloseCode.goingAway);
  });

  // OT-SES-242: the four scenarios `client-reads-a-close-with-no-reason-as-going-away` (the application error code 0 and an empty
  // reason), `client-reads-a-done-close`, `client-reads-a-close-whose-reason-is-not-its-name` (going-away with the reason `done`)
  // and `client-reads-a-code-outside-the-table` (10).
  test('OT-SES-242 the four closes a client reads', () {
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 0, reason: '')),
      SessionCloseCode.goingAway,
    );
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 0, reason: 'done')),
      SessionCloseCode.done,
    );
    expect(
      mapBrowserClose(
        BrowserCloseInfo(
          closeCode: SessionCloseCode.goingAway.wire,
          reason: 'done',
        ),
      ),
      SessionCloseCode.protocolViolation,
    );
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 10, reason: 'x')),
      SessionCloseCode.protocolViolation,
    );
  });

  test('peer close bytes map the way the reference binding does', () {
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 0, reason: '')),
      SessionCloseCode.goingAway,
    );
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 0, reason: 'done')),
      SessionCloseCode.done,
    );
    expect(
      mapBrowserClose(
        const BrowserCloseInfo(closeCode: 1, reason: 'protocol-violation'),
      ),
      SessionCloseCode.protocolViolation,
    );
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 0, reason: 'x')),
      SessionCloseCode.protocolViolation,
    );
    expect(
      mapBrowserClose(const BrowserCloseInfo(closeCode: 99, reason: 'done')),
      SessionCloseCode.protocolViolation,
    );
  });

  test('a peer close is visible before the control read completes', () async {
    final session = await openFake(fake);
    final read = session.control.read();
    SessionCloseCode? codeAtRead;
    unawaited(read.then((_) => codeAtRead = session.closeCode));
    fake.completeClose(
      BrowserCloseInfo(
        closeCode: SessionCloseCode.done.wire,
        reason: SessionCloseCode.done.reason,
      ),
    );
    await _flush();
    expect(await read, isNull);
    expect(codeAtRead, SessionCloseCode.done);
    expect(session.closeCode, SessionCloseCode.done);
  });

  test('reset cancels the reader and aborts the writer', () async {
    final session = await openFake(fake);
    final stream = await session.openStream();
    await stream.reset(StreamResetCode.refused);
    final opened = fake.created.last;
    expect(opened.writerAbortCode, StreamResetCode.refused.wire);
    expect(opened.readerCancelled, isTrue);
    expect(opened.readerCancelCode, StreamResetCode.refused.wire);
    expect(opened.writerFinished, isFalse);
  });

  test('finish is send-FIN only; the reader stays', () async {
    final session = await openFake(fake);
    await session.control.finish();
    expect(fake.created.single.writerFinished, isTrue);
    expect(fake.created.single.readerCancelled, isFalse);
  });

  test('session close cancels open stream readers', () async {
    final session = await openFake(fake);
    await session.openStream();
    await session.close(SessionCloseCode.goingAway);
    await _flush();
    expect(fake.created.first.readerCancelled, isTrue);
    expect(fake.created.last.readerCancelled, isTrue);
  });

  test('dropping the session closes the browser transport', () async {
    final dropped = await _connectThenDrop();
    await _collectUntil(() => dropped.closes.isNotEmpty);
    expect(dropped.closes, [(0, '')]);
  });

  test('openStream across close cancels the new stream', () async {
    final session = await openFake(fake);
    fake.holdCreate = true;
    final pending = session.openStream();
    await _flush();
    expect(fake.createHeld, isNotNull);
    await session.close(SessionCloseCode.done);
    fake.createHeld!.complete();
    await expectLater(pending, throwsStateError);
    expect(fake.created, hasLength(2));
    expect(fake.created.last.readerCancelled, isTrue);
    expect(fake.created.last.writerAbortCode, StreamResetCode.refused.wire);
    expect(fake.created.first.readerCancelled, isTrue);
  });

  test('close detaches the finalizer so a later drop is a no-op', () async {
    final lifetime = RecordingLifetime();
    final session = await openFake(fake, lifetime: lifetime);
    await session.close(SessionCloseCode.done);
    expect(lifetime.released, isTrue);
    lifetime.drop();
    expect(fake.closes, hasLength(1));
  });

  test('idle and keep-alive bounds are refused before connect', () async {
    await expectLater(
      openFake(fake, idleTimeout: const Duration(seconds: 29)),
      throwsArgumentError,
    );
    await expectLater(
      openFake(fake, keepAliveInterval: const Duration(milliseconds: 999)),
      throwsArgumentError,
    );
    expect(fake.created, isEmpty);
  });

  test('a query, userinfo or fragment never reaches connect', () async {
    var opened = 0;
    Future<BrowserTransport> refuse({
      required Uri url,
      required List<Uint8List> serverCertificateHashes,
      required List<String> protocols,
    }) async {
      opened++;
      return fake;
    }

    await expectLater(
      openBrowserSession(
        url: Uri.parse('https://example.com/path?x=1'),
        codec: SessionCodecKind.messagePack,
        open: refuse,
      ),
      throwsArgumentError,
    );
    await expectLater(
      openBrowserSession(
        url: Uri.parse('https://user:secret@example.com/'),
        codec: SessionCodecKind.messagePack,
        open: refuse,
      ),
      throwsArgumentError,
    );
    await expectLater(
      openBrowserSession(
        url: Uri.parse('https://example.com/path#frag'),
        codec: SessionCodecKind.messagePack,
        open: refuse,
      ),
      throwsArgumentError,
    );
    await expectLater(
      openBrowserSession(
        url: Uri.parse('https://example.com:0/'),
        codec: SessionCodecKind.messagePack,
        open: refuse,
      ),
      throwsArgumentError,
    );
    expect(opened, 0);
  });

  test('an unoffered protocol closes as a protocol violation', () async {
    fake.selectedProtocol = 'other';
    await expectLater(openFake(fake), throwsA(isA<BrowserConnectException>()));
    expect(fake.closes.single.$1, SessionCloseCode.protocolViolation.wire);
    expect(fake.created, isEmpty);
  });

  test('a missing protocol closes as a protocol violation', () async {
    fake.selectedProtocol = null;
    await expectLater(openFake(fake), throwsA(isA<BrowserConnectException>()));
    expect(fake.closes.single.$1, SessionCloseCode.protocolViolation.wire);
    expect(fake.closes.single.$2, SessionCloseCode.protocolViolation.reason);
    expect(fake.created, isEmpty);
  });

  test('an empty protocol closes as a protocol violation', () async {
    fake.selectedProtocol = '';
    await expectLater(openFake(fake), throwsA(isA<BrowserConnectException>()));
    expect(fake.closes.single.$1, SessionCloseCode.protocolViolation.wire);
    expect(fake.created, isEmpty);
  });

  test('a connect that finishes after the timeout is closed', () async {
    fake.holdReady = true;
    final attempt = openFake(
      fake,
      connectTimeout: const Duration(milliseconds: 30),
    );
    await expectLater(attempt, throwsA(isA<BrowserConnectException>()));
    fake.readyHeld!.complete();
    await _flush();
    expect(fake.closes, isNotEmpty);
    expect(fake.closes.single.$1, 0);
  });

  test('a frame split across chunks is one read', () async {
    final session = await openFake(fake);
    final read = session.control.read();
    fake.created.single.completeRead(
      BrowserReadResult.data(Uint8List.fromList(const [0x01])),
    );
    await _flush();
    fake.created.single.completeRead(
      BrowserReadResult.data(Uint8List.fromList(const [0x01, 0xAA])),
    );
    expect(await read, Uint8List.fromList(const [0x01, 0x01, 0xAA]));
  });

  test(
    'cancelRead completes without a close code and a later read works',
    () async {
      final session = await openFake(fake);
      final blocked = session.control.read();
      session.control.cancelRead();
      expect(await blocked, isNull);
      expect(session.closeCode, isNull);
      expect(fake.created.single.readerCancelled, isFalse);
      final next = session.control.read();
      fake.created.single.completeRead(BrowserReadResult.data(_endFrame()));
      expect(await next, _endFrame());
    },
  );

  test('abandon while waiting does not start a second write', () async {
    final session = await openFake(fake);
    fake.created.single.holdWrite = true;
    final first = session.control.write(_endFrame());
    final abandon = Completer<void>();
    final second = session.control.write(_endFrame(), abandon: abandon.future);
    await _flush();
    expect(fake.created.single.writes, hasLength(1));
    abandon.complete();
    await expectLater(second, throwsA(isA<SessionCancelled>()));
    expect(fake.created.single.writes, hasLength(1));
    fake.created.single.completeWrite();
    await first;
  });

  test('a truncated control frame closes as a protocol violation', () async {
    final session = await openFake(fake);
    final read = session.control.read();
    fake.created.single.completeRead(
      BrowserReadResult.data(Uint8List.fromList(const [0x01])),
    );
    await _flush();
    fake.created.single.completeRead(const BrowserReadResult.end());
    expect(await read, isNull);
    expect(session.closeCode, SessionCloseCode.protocolViolation);
  });
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

@pragma('vm:never-inline')
Future<FakeBrowser> _connectThenDrop() async {
  final isolated = FakeBrowser()..selectedProtocol = ProtocolTokens.messagePack;
  final session = await openFake(
    isolated,
    lifetime: const FinalizerBrowserLifetime(),
  );
  expect(session.control, isA<DuplexStream>());
  return isolated;
}

/// Forces garbage collections until [done] holds (here: the finalizer of the dropped session closed the browser
/// transport), or fails after 10 s. It waits for the effect itself: a finalizer of another object that ran first says
/// nothing about the finalizer of the session, which the collector runs in no promised order.
Future<void> _collectUntil(bool Function() done) async {
  final stop = DateTime.now().add(const Duration(seconds: 10));
  final garbage = <List<int>>[];
  while (!done()) {
    if (DateTime.now().isAfter(stop)) {
      fail('the garbage collector did not run the finalizer within 10 s');
    }
    garbage.add(List<int>.filled(256 * 1024, garbage.length));
    if (garbage.length >= 80) {
      garbage.clear();
    }
    await Future<void>.delayed(Duration.zero);
  }
}

Uint8List _endFrame() => Uint8List.fromList(const [0x12, 0x00]);
