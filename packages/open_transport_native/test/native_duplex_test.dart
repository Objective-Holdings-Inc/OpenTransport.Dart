import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_native/open_transport_native.dart'
    show connectNativeSession, nativeBaseAddress;
import 'package:open_transport_native/src/native/native_status.dart';
import 'package:open_transport_native/src/native/native_transport.dart';
import 'package:open_transport_native/src/session/native_duplex.dart';
import 'package:open_transport_native/src/session/peer_close.dart';
import 'package:test/test.dart';

import 'support/collect_garbage.dart';

void main() {
  late FakeNative fake;

  setUp(() => fake = FakeNative());

  tearDown(() {
    fake.completeClose(
      NativeReply(NativeStatus.peerClose, 0, Uint8List.fromList(const [0])),
    );
  });

  test('a peer close is visible before the control read completes', () async {
    final session = await _open(fake);
    final read = session.control.read();
    SessionCloseCode? codeAtRead;
    unawaited(read.then((_) => codeAtRead = session.closeCode));
    fake.completeRead(const NativeReply(NativeStatus.sessionLost, 0, null));
    await _flush();
    expect(codeAtRead, isNull);
    expect(session.closeCode, isNull);
    fake.completeClose(NativeReply(NativeStatus.peerClose, 0, _doneCapsule()));
    await _flush();
    expect(await read, isNull);
    expect(codeAtRead, SessionCloseCode.done);
    expect(session.closeCode, SessionCloseCode.done);
  });

  test('a peer reset reports the application code and no close code', () async {
    final session = await _open(fake);
    final read = session.control.read();
    fake.completeRead(const NativeReply(NativeStatus.reset, 2, null));
    expect(await read, isNull);
    expect(session.control.peerReset, StreamResetCode.frameError);
    expect(session.closeCode, isNull);
  });

  test('whenPeerReset completes with the code of a reset that a read meets (issue 98)', () async {
    final session = await _open(fake);
    StreamResetCode? seen;
    unawaited(session.control.whenPeerReset.then((code) => seen = code));
    final read = session.control.read();
    await _flush();
    expect(seen, isNull);
    fake.completeRead(const NativeReply(NativeStatus.reset, 2, null));
    expect(await read, isNull);
    await _flush();
    expect(seen, StreamResetCode.frameError);
  });

  test('whenPeerReset completes with the code of a reset that a write meets (issue 98)', () async {
    final session = await _open(fake);
    StreamResetCode? seen;
    unawaited(session.control.whenPeerReset.then((code) => seen = code));
    final write = session.control.write(_endFrame());
    fake.completeWrite(const NativeReply(NativeStatus.reset, 3, null));
    await expectLater(write, throwsStateError);
    await _flush();
    expect(seen, StreamResetCode.tooLarge);
  });

  test('a peer reset is no refusal of the binding (issue 98)', () async {
    final session = await _open(fake);
    final read = session.control.read();
    fake.completeRead(const NativeReply(NativeStatus.reset, 2, null));
    expect(await read, isNull);
    expect(session.control.peerReset, StreamResetCode.frameError);
    expect(session.control.refusal, isNull);
  });

  test('a stream that ends in the middle of a frame is a refusal of the binding, not a peer reset (issue 98)', () async {
    final session = await _open(fake);
    final stream = await _openStream(session, fake, 21);
    StreamResetCode? seen;
    unawaited(stream.whenPeerReset.then((code) => seen = code));
    final read = stream.read();
    await _flush();
    // A type byte and no length, then the end of the stream: the binding resets the stream `frame-error`.
    fake.completeRead(
      NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x11])),
    );
    await _flush();
    fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
    await _flush();
    fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
    expect(await read, isNull);
    await _flush();
    expect(fake.resetArgs.last, (21, StreamResetCode.frameError.wire));
    expect(stream.refusal, StreamResetCode.frameError);
    expect(stream.peerReset, isNull);
    expect(seen, isNull);
    expect(
      (await SessionFrames.read(
        stream,
        SessionTransportKind.webTransport,
      )).refused,
      isTrue,
    );
  });

  test('a stream that the binding refused is freed with its reset, once, and a later read ends at once (issue 115)', () async {
    final session = await _open(fake);
    final stream = await _openStream(session, fake, 21);
    final read = stream.read();
    await _flush();
    fake.completeRead(
      NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x11])),
    );
    await _flush();
    fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
    await _flush();
    expect(fake.freed, isEmpty, reason: 'the reset is not answered yet');
    fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
    expect(await read, isNull);
    await _flush();
    expect(fake.resetArgs, [(21, StreamResetCode.frameError.wire)]);
    expect(fake.freed, [21], reason: 'the refusal frees the handle');
    expect(stream.refusal, StreamResetCode.frameError);
    // The stream is gone in the core: the reader of a later read learns the end and nothing reaches the core.
    expect(await stream.read(), isNull);
    expect(fake.freed, [21]);
    // The call layer resets a refused stream it learns of: that is the same reset, not another one.
    await stream.reset(StreamResetCode.frameError);
    expect(fake.resetArgs, [(21, StreamResetCode.frameError.wire)]);
    expect(fake.freed, [21]);
  });

  test('a stream that the caller reset is no refusal of the binding, and is reset once (issue 98)', () async {
    final session = await _open(fake);
    final stream = await _openStream(session, fake, 21);
    final read = stream.read();
    await _flush();
    fake.completeRead(
      NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x11])),
    );
    await _flush();
    final resetting = stream.reset(StreamResetCode.cancel);
    await _flush();
    fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
    await _flush();
    fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
    await resetting;
    expect(await read, isNull);
    expect(stream.refusal, isNull);
    expect(stream.peerReset, isNull);
    expect(fake.resetArgs, [(21, StreamResetCode.cancel.wire)]);
  });

  test('an unmapped reset code is internal-error', () async {
    final session = await _open(fake);
    final read = session.control.read();
    fake.completeRead(const NativeReply(NativeStatus.reset, -1, null));
    expect(await read, isNull);
    expect(session.control.peerReset, StreamResetCode.internalError);
  });

  test(
    'cancelRead completes without a close code and a later read works',
    () async {
      final session = await _open(fake);
      final blocked = session.control.read();
      session.control.cancelRead();
      expect(await blocked, isNull);
      expect(session.closeCode, isNull);
      expect(fake.cancelReads, 1);
      fake.completeRead(const NativeReply(NativeStatus.cancelled, 0, null));
      await _flush();
      final next = session.control.read();
      fake.completeRead(NativeReply(NativeStatus.ok, 0, _endFrame()));
      expect(await next, _endFrame());
      expect(session.closeCode, isNull);
    },
  );

  test('idle and keep-alive bounds are refused before connect', () async {
    await expectLater(
      _open(fake, idleTimeout: const Duration(seconds: 29)),
      throwsArgumentError,
    );
    await expectLater(
      _open(fake, keepAliveInterval: const Duration(milliseconds: 999)),
      throwsArgumentError,
    );
    await expectLater(
      _open(fake, idleTimeout: const Duration(seconds: 30, microseconds: 1)),
      throwsArgumentError,
    );
    expect(fake.connectCalls, 0);
  });

  test('a query, userinfo or fragment never reaches connect', () async {
    await expectLater(
      _open(fake, url: Uri.parse('https://example.com/path?x=1')),
      throwsArgumentError,
    );
    await expectLater(
      _open(fake, url: Uri.parse('https://user:secret@example.com/')),
      throwsArgumentError,
    );
    await expectLater(
      _open(fake, url: Uri.parse('https://example.com/path#frag')),
      throwsArgumentError,
    );
    await expectLater(
      _open(fake, url: Uri.parse('https://example.com:0/')),
      throwsArgumentError,
    );
    expect(fake.connectCalls, 0);
  });

  test('the connector receives exactly the injected Uri', () async {
    final injected = nativeBaseAddress(
      environment: const {
        'OT_BASE_ADDRESS': 'https://bound.example.test/notes',
      },
    );
    await _open(fake, url: injected);
    expect(fake.connectedUrls, ['https://bound.example.test/notes']);
  });

  test(
    'two sessions on two hosts at once each reach their own address',
    () async {
      final other = FakeNative();
      addTearDown(
        () => other.completeClose(
          NativeReply(NativeStatus.peerClose, 0, Uint8List.fromList(const [0])),
        ),
      );
      final first = await _open(
        fake,
        url: nativeBaseAddress(
          environment: const {'OT_BASE_ADDRESS': 'https://a.example.test/x'},
        ),
      );
      final second = await _open(
        other,
        url: nativeBaseAddress(
          environment: const {'OT_BASE_ADDRESS': 'https://b.example.test/x'},
        ),
      );
      expect(fake.connectedUrls, ['https://a.example.test/x']);
      expect(other.connectedUrls, ['https://b.example.test/x']);
      expect(first, isNot(same(second)));
    },
  );

  test('the protocol token is offered and a caller token is refused', () async {
    final session = await _open(fake);
    expect(fake.allowAny, isFalse);
    expect(fake.idleMs, 30000);
    expect(fake.keepAliveMs, 10000);
    expect(_headerMap(fake.headers!), {
      'wt-available-protocols': '"opentransport.1.msgpack"',
    });
    await session.close(SessionCloseCode.done);
    await expectLater(
      _open(fake, headers: const {'wt-available-protocols': '"other"'}),
      throwsArgumentError,
    );
  });

  test('abandon while waiting does not start a second write', () async {
    final session = await _open(fake);
    final first = session.control.write(_endFrame());
    final abandon = Completer<void>();
    final second = session.control.write(_endFrame(), abandon: abandon.future);
    await _flush();
    expect(fake.writes, 1);
    abandon.complete();
    await expectLater(second, throwsA(isA<SessionCancelled>()));
    expect(fake.writes, 1);
    expect(fake.cancelWrites, 0);
    fake.completeWrite(const NativeReply(NativeStatus.ok, 0, null));
    await first;
  });

  test('abandon of the in-flight write cancels it', () async {
    final session = await _open(fake);
    final abandon = Completer<void>();
    final write = session.control.write(_endFrame(), abandon: abandon.future);
    expect(fake.writes, 1);
    abandon.complete();
    await _flush();
    expect(fake.cancelWrites, 1);
    fake.completeWrite(const NativeReply(NativeStatus.cancelled, 0, null));
    await expectLater(write, throwsA(isA<SessionCancelled>()));
  });

  test('one write is in flight', () async {
    final session = await _open(fake);
    final first = session.control.write(_endFrame());
    final second = session.control.write(_endFrame());
    await _flush();
    expect(fake.writes, 1);
    fake.completeWrite(const NativeReply(NativeStatus.ok, 0, null));
    await first;
    await _flush();
    expect(fake.writes, 2);
    fake.completeWrite(const NativeReply(NativeStatus.ok, 0, null));
    await second;
  });

  test('a datagram closes the session as a protocol violation', () async {
    final session = await _open(fake);
    await session.sendDatagram(Uint8List.fromList(const [1, 2]));
    expect(session.closeCode, SessionCloseCode.protocolViolation);
    expect(fake.closes.single.$2, SessionCloseCode.protocolViolation.wire);
    expect(
      utf8.decode(fake.closes.single.$3),
      SessionCloseCode.protocolViolation.reason,
    );
    expect(await session.datagrams.isEmpty, isTrue);
    expect(await session.acceptStreams().isEmpty, isTrue);
  });

  test('close sends the code and its name', () async {
    final session = await _open(fake);
    await session.close(SessionCloseCode.done);
    expect(fake.closes.single.$2, SessionCloseCode.done.wire);
    expect(utf8.decode(fake.closes.single.$3), 'done');
    expect(session.closeCode, SessionCloseCode.done);
  });

  test('loseConnection closes the native session with code 0 and no reason, so no session close code is written (OT-SES-264)', () async {
    final session = await _open(fake);
    final pending = session.control.read();
    expect(session, isA<LostConnection>());
    final lost = session as LostConnection..loseConnection();
    expect(session.closeCode, SessionCloseCode.goingAway);
    expect(fake.closes, hasLength(1));
    expect(fake.closes.single.$2, 0);
    expect(fake.closes.single.$3, isEmpty);
    await session.whenClosed;
    expect(await pending, isNull);
    // A second call, and a close after it, close nothing again.
    lost.loseConnection();
    await session.close(SessionCloseCode.done);
    expect(fake.closes, hasLength(1));
    expect(session.closeCode, SessionCloseCode.goingAway);
  });

  test('a frame split across chunks is one read', () async {
    final session = await _open(fake);
    final read = session.control.read();
    fake.completeRead(
      NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x01])),
    );
    await _flush();
    fake.completeRead(
      NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x01, 0xAA])),
    );
    expect(await read, Uint8List.fromList(const [0x01, 0x01, 0xAA]));
  });

  test('a frame over the ceiling returns only its header', () async {
    final session = await _open(fake);
    final read = session.control.read();
    final header = Uint8List.fromList(const [0x01, 0x80, 0x00, 0x4E, 0x20]);
    final chunk = Uint8List(header.length + 10)
      ..setRange(0, header.length, header)
      ..fillRange(header.length, header.length + 10, 0x11);
    fake.completeRead(NativeReply(NativeStatus.ok, 0, chunk));
    expect(await read, header);
  });

  test('a clean end does not invent a close code', () async {
    final session = await _open(fake);
    final read = session.control.read();
    fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
    expect(await read, isNull);
    expect(session.closeCode, isNull);
  });

  test('a truncated control frame closes as a protocol violation', () async {
    final session = await _open(fake);
    final read = session.control.read();
    SessionCloseCode? codeAtRead;
    unawaited(read.then((_) => codeAtRead = session.closeCode));
    fake.completeRead(
      NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x01])),
    );
    await _flush();
    fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
    expect(await read, isNull);
    expect(codeAtRead, SessionCloseCode.protocolViolation);
    expect(session.closeCode, SessionCloseCode.protocolViolation);
  });

  test('reset sends the application code and drops the stream', () async {
    final session = await _open(fake);
    final opening = session.openStream();
    await _flush();
    fake.completeOpen(const NativeReply(NativeStatus.ok, 21, null));
    final stream = await opening;
    final resetting = stream.reset(StreamResetCode.refused);
    await _flush();
    expect(fake.resetArgs.single, (21, StreamResetCode.refused.wire));
    fake.completeReset(const NativeReply(NativeStatus.ok, 1, null));
    await resetting;
    expect(fake.freed, [21]);
  });

  group('a stream whose two directions ended is freed, once, and only then (OT-SES-333, OT-SES-951)', () {
    test(
      'the terminal frame and the FIN of the peer, then our finish',
      () async {
        final session = await _open(fake);
        final stream = await _openStream(session, fake, 21);
        await _writeEnd(stream, fake);
        await _readFrame(stream, fake, _endFrame());
        expect(fake.freed, isEmpty);

        // Nobody reads on after the terminal frame, so the stream reads the FIN itself.
        await _flush();
        fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
        await _flush();
        expect(fake.freed, isEmpty);

        await stream.finish();
        expect(fake.freed, [21]);
        expect(fake.live.keys, unorderedEquals([7, 9]));

        // A read after the end is the end, and a reset of a stream that is gone makes no native call.
        expect(await stream.read(), isNull);
        await stream.reset(StreamResetCode.cancel);
        expect(fake.resetArgs, isEmpty);
        expect(fake.freed, [21]);
      },
    );

    test(
      'our finish, then the terminal frame and the FIN of the peer',
      () async {
        final session = await _open(fake);
        final stream = await _openStream(session, fake, 21);
        await _writeEnd(stream, fake);
        await stream.finish();
        await _readFrame(stream, fake, _endFrame());
        expect(fake.freed, isEmpty);
        await _flush();
        fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
        await _flush();
        expect(fake.freed, [21]);
      },
    );

    test('a FIN without a terminal frame is no end: the refusal resets the stream, and that frees it (OT-SES-331)', () async {
      final session = await _open(fake);
      final stream = await _openStream(session, fake, 21);
      await stream.finish();
      final ended = stream.read();
      await _flush();
      fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
      expect(await ended, isNull);
      expect(fake.freed, isEmpty);

      final refusing = stream.reset(StreamResetCode.frameError);
      await _flush();
      expect(fake.resetArgs, [(21, StreamResetCode.frameError.wire)]);
      fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
      await refusing;
      expect(fake.freed, [21]);
    });

    test('a PROBLEM stops our sending: its FIN ends both directions', () async {
      final session = await _open(fake);
      final stream = await _openStream(session, fake, 21);
      await _readFrame(stream, fake, Uint8List.fromList(const [0x13, 0x00]));
      await _flush();
      fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
      await _flush();
      expect(fake.freed, [21]);
    });

    test('a refusal of the terminal frame before the FIN still reaches the core with its code', () async {
      final session = await _open(fake);
      final stream = await _openStream(session, fake, 21);
      await stream.finish();
      await _readFrame(stream, fake, _endFrame());
      await _flush();
      final refusing = stream.reset(StreamResetCode.frameError);
      await _flush();
      expect(fake.resetArgs, [(21, StreamResetCode.frameError.wire)]);
      fake
        ..completeRead(const NativeReply(NativeStatus.cancelled, 0, null))
        ..completeReset(const NativeReply(NativeStatus.ok, 0, null));
      await refusing;
      expect(fake.freed, [21]);
    });

    test(
      'bytes after the terminal frame keep the stream and are judged by a read',
      () async {
        final session = await _open(fake);
        final stream = await _openStream(session, fake, 21);
        await stream.finish();
        final both = Uint8List.fromList([..._endFrame(), ..._endFrame()]);
        await _readFrame(stream, fake, _endFrame(), delivered: both);
        await _flush();
        expect(fake.freed, isEmpty);
        expect(await stream.read(), _endFrame());
      },
    );

    test('a partial frame and the FIN: the violation is reset with frame-error, and the reset frees the handle (issue 115)', () async {
      final session = await _open(fake);
      final stream = await _openStream(session, fake, 21);
      await stream.finish();
      final reading = stream.read();
      await _flush();
      fake.completeRead(
        NativeReply(NativeStatus.ok, 0, Uint8List.fromList(const [0x01])),
      );
      await _flush();
      fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
      await _flush();
      expect(fake.resetArgs, [(21, StreamResetCode.frameError.wire)]);
      fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
      expect(await reading, isNull);
      expect(fake.freed, [21]);
    });

    test('a reset that the background read of the FIN meets is the reset of the peer', () async {
      final session = await _open(fake);
      final stream = await _openStream(session, fake, 21);
      StreamResetCode? seen;
      unawaited(stream.whenPeerReset.then((code) => seen = code));
      await _readFrame(stream, fake, _endFrame());
      await _flush();
      fake.completeRead(const NativeReply(NativeStatus.reset, 2, null));
      await _flush();
      expect(seen, StreamResetCode.frameError);
      expect(stream.peerReset, StreamResetCode.frameError);
      expect(fake.freed, isEmpty);
    });

    test('a reset that is under way owns the free: the FIN does not free the stream beneath it', () async {
      final session = await _open(fake);
      final stream = await _openStream(session, fake, 21);
      await _readFrame(stream, fake, Uint8List.fromList(const [0x13, 0x00]));
      await _flush();
      final refusing = stream.reset(StreamResetCode.frameError);
      await _flush();
      fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
      await _flush();
      expect(fake.resetArgs, [(21, StreamResetCode.frameError.wire)]);
      expect(fake.freed, isEmpty);
      fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
      await refusing;
      expect(fake.freed, [21]);
    });

    test(
      'a write that is still running is let finish before the stream is freed',
      () async {
        final session = await _open(fake);
        final stream = await _openStream(session, fake, 21);
        final writing = stream.write(_endFrame());
        await _readFrame(stream, fake, _endFrame());
        await _flush();
        fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
        await stream.finish();
        await _flush();
        expect(fake.freed, isEmpty);
        fake.completeWrite(const NativeReply(NativeStatus.ok, 0, null));
        await writing;
        await _flush();
        expect(fake.freed, [21]);
      },
    );

    test('the control stream is never freed by what its calls do', () async {
      final session = await _open(fake);
      await session.control.finish();
      final frame = session.control.read();
      await _flush();
      fake.completeRead(NativeReply(NativeStatus.ok, 0, _endFrame()));
      await frame;
      await _flush();
      expect(fake.freed, isEmpty);
    });

    test('a session carries more calls than the operation cap when each call frees its stream', () async {
      final session = await _open(fake);
      const calls = 300;
      for (var call = 0; call < calls; call++) {
        final stream = await _openStream(session, fake, 100 + call);
        await _writeEnd(stream, fake);
        await stream.finish();
        await _readFrame(stream, fake, _endFrame());
        await _flush();
        fake.completeRead(const NativeReply(NativeStatus.end, 0, null));
        await _flush();
      }

      expect(fake.freed, [for (var call = 0; call < calls; call++) 100 + call]);
      expect(fake.live.keys, unorderedEquals([7, 9]));
    });
  });

  test('a connect that finishes after the timeout is closed', () async {
    fake.holdConnect = true;
    final attempt = _open(
      fake,
      connectTimeout: const Duration(milliseconds: 30),
    );
    await expectLater(attempt, throwsA(isA<NativeConnectException>()));
    fake.connectHeld!.complete(NativeReply(NativeStatus.ok, 4, _i64(5)));
    await _flush();
    expect(fake.closes.single.$1, 4);
    expect(fake.closes.single.$2, 0);
    expect(fake.closes.single.$3, isEmpty);
  });

  group('native connect error and retry boundary', () {
    test('non-265 and exhausted 265 native connect failures fail on attempt 1 without a second Dart retry layer', () async {
      final lifetime = RecordingLifetime();

      // Exhausted H3_SETTINGS_ERROR from the core surfaces once and leaks no handles.
      fake.nextConnectReply = NativeReply(
        NativeStatus.error,
        0,
        utf8.encode('stream reset by peer: error 265'),
      );
      await expectLater(
        _open(fake, lifetime: lifetime),
        throwsA(
          isA<NativeConnectException>().having(
            (error) => error.message,
            'message',
            contains('265'),
          ),
        ),
      );
      expect(fake.connectCalls, 1);
      expect(fake.live, isEmpty);
      expect(lifetime.bound, isEmpty);

      // Non-265 transport error fails immediately without retry.
      fake.nextConnectReply = NativeReply(
        NativeStatus.error,
        0,
        utf8.encode('closed by peer: 256'),
      );
      await expectLater(
        _open(fake, lifetime: lifetime),
        throwsA(isA<NativeConnectException>()),
      );
      expect(fake.connectCalls, 2);
      expect(fake.live, isEmpty);
      expect(lifetime.bound, isEmpty);

      // HTTP rejection fails immediately without retry.
      fake.nextConnectReply = const NativeReply(
        NativeStatus.rejected,
        403,
        null,
      );
      await expectLater(
        _open(fake, lifetime: lifetime),
        throwsA(
          isA<NativeConnectException>().having(
            (error) => error.statusCode,
            'statusCode',
            403,
          ),
        ),
      );
      expect(fake.connectCalls, 3);
      expect(fake.live, isEmpty);
      expect(lifetime.bound, isEmpty);
    });

    test('a core recovery within connectTimeout establishes one session and binds its handles once', () async {
      final lifetime = RecordingLifetime();
      fake.holdConnect = true;
      final opening = _open(
        fake,
        connectTimeout: const Duration(milliseconds: 500),
        lifetime: lifetime,
      );
      await _flush();
      expect(fake.connectCalls, 1);
      expect(fake.connectTimeoutMs, 500);
      fake.live
        ..[7] = 0
        ..[9] = 7;
      fake.connectHeld!.complete(NativeReply(NativeStatus.ok, 7, _i64(9)));
      final session = await opening;
      expect(fake.connectCalls, 1);
      expect(lifetime.bound, {7: true, 9: false});
      await session.close(SessionCloseCode.done);
      expect(fake.live, isEmpty);
    });

    test('timeout during an in-flight connect makes no second attempt and closes any late handle', () async {
      final lifetime = RecordingLifetime();
      fake.holdConnect = true;
      final opening = _open(
        fake,
        connectTimeout: const Duration(milliseconds: 25),
        lifetime: lifetime,
      );
      await expectLater(opening, throwsA(isA<NativeConnectException>()));
      expect(fake.connectCalls, 1);
      expect(lifetime.bound, isEmpty);
      fake.live
        ..[11] = 0
        ..[12] = 11;
      fake.connectHeld!.complete(NativeReply(NativeStatus.ok, 11, _i64(12)));
      await _flush();
      expect(fake.closes.single.$1, 11);
      expect(fake.live, isEmpty);
      expect(lifetime.bound, isEmpty);
    });
  });

  test('connectTimeout is validated and forwarded in milliseconds', () async {
    final opened = await openNativeSession(
      url: Uri.parse('https://example.com/session'),
      codec: SessionCodecKind.messagePack,
      transport: fake,
    );
    expect(fake.connectTimeoutMs, 15000);
    await opened.close(SessionCloseCode.done);

    fake.connectTimeoutMs = null;
    final connected = await connectNativeSession(
      url: Uri.parse('https://example.com/session'),
      codec: SessionCodecKind.messagePack,
      transport: fake,
      lifetime: const NoNativeLifetime(),
    );
    expect(fake.connectTimeoutMs, 15000);
    await connected.close(SessionCloseCode.done);

    final custom = await _open(
      fake,
      connectTimeout: const Duration(seconds: 7),
    );
    expect(fake.connectTimeoutMs, 7000);
    await custom.close(SessionCloseCode.done);

    final subMs = await _open(
      fake,
      connectTimeout: const Duration(microseconds: 500),
    );
    expect(fake.connectTimeoutMs, 1);
    await subMs.close(SessionCloseCode.done);

    final rejected = FakeNative();
    await expectLater(
      _open(rejected, connectTimeout: Duration.zero),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(
      _open(rejected, connectTimeout: const Duration(milliseconds: -1)),
      throwsA(isA<ArgumentError>()),
    );
    expect(rejected.connectCalls, 0);
  });

  group('handle lifetime', () {
    late RecordingLifetime lifetime;

    setUp(() => lifetime = RecordingLifetime());

    test('closing twice closes the native session once', () async {
      final session = await _open(fake, lifetime: lifetime);
      await session.close(SessionCloseCode.done);
      await session.close(SessionCloseCode.done);
      expect(fake.closes.map((close) => close.$1), [7]);
      expect(lifetime.released, [7, 9]);
      expect(lifetime.bound, {7: true, 9: false});
    });

    test(
      'closing the session releases every child token and frees no child twice',
      () async {
        final session = await _open(fake, lifetime: lifetime);
        final first = await _openStream(session, fake, 21);
        final second = await _openStream(session, fake, 22);
        await session.close(SessionCloseCode.done);
        expect(fake.closes.map((close) => close.$1), [7]);
        expect(lifetime.released, unorderedEquals([7, 9, 21, 22]));
        expect(fake.live, isEmpty);

        await first.reset(StreamResetCode.refused);
        await second.reset(StreamResetCode.refused);
        expect(fake.resetArgs, isEmpty);
        expect(fake.freed, isEmpty);
        expect(lifetime.released, hasLength(4));
      },
    );

    test('a failed reset fails every later reset with the same error and no second native call', () async {
      final session = await _open(fake, lifetime: lifetime);
      final stream = await _openStream(session, fake, 21);
      final first = stream.reset(StreamResetCode.refused);
      await _flush();
      fake.completeReset(
        NativeReply(
          NativeStatus.error,
          0,
          Uint8List.fromList('gone'.codeUnits),
        ),
      );
      Object? firstError;
      try {
        await first;
      } on StateError catch (e) {
        firstError = e;
      }
      expect(firstError, isA<StateError>());
      await expectLater(
        stream.reset(StreamResetCode.cancel),
        throwsA(same(firstError)),
      );
      expect(fake.resetArgs, [(21, StreamResetCode.refused.wire)]);
      expect(fake.freed, isEmpty);
    });

    test('two resets with different codes send the first code only', () async {
      final session = await _open(fake, lifetime: lifetime);
      final stream = await _openStream(session, fake, 21);
      final first = stream.reset(StreamResetCode.refused);
      final second = stream.reset(StreamResetCode.cancel);
      await _flush();
      fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
      await first;
      await second;
      expect(fake.resetArgs, [(21, StreamResetCode.refused.wire)]);
      expect(fake.freed, [21]);
    });

    test('a child reset twice frees the native stream once', () async {
      final session = await _open(fake, lifetime: lifetime);
      final stream = await _openStream(session, fake, 21);
      final first = stream.reset(StreamResetCode.refused);
      final second = stream.reset(StreamResetCode.refused);
      await _flush();
      expect(fake.resetArgs, [(21, StreamResetCode.refused.wire)]);
      fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
      await first;
      await second;
      await stream.reset(StreamResetCode.refused);
      expect(fake.resetArgs, hasLength(1));
      expect(fake.freed, [21]);
      expect(lifetime.released, [21]);

      await session.close(SessionCloseCode.done);
      expect(lifetime.released, [21, 7, 9]);
    });

    test(
      'a reset that completes after the session closed frees nothing',
      () async {
        final session = await _open(fake, lifetime: lifetime);
        final stream = await _openStream(session, fake, 21);
        final resetting = stream.reset(StreamResetCode.refused);
        await _flush();
        await session.close(SessionCloseCode.done);
        fake.completeReset(const NativeReply(NativeStatus.ok, 0, null));
        await resetting;
        expect(fake.freed, isEmpty);
        expect(lifetime.released, unorderedEquals([7, 9, 21]));
      },
    );

    test('a close during an in-flight read and write ends both and frees nothing twice', () async {
      final session = await _open(fake, lifetime: lifetime);
      final stream = await _openStream(session, fake, 21);
      final read = stream.read();
      final write = stream.write(_endFrame());
      await _flush();
      expect(fake.writes, 1);

      await session.close(SessionCloseCode.done);
      expect(await read, isNull);
      expect(fake.cancelReads, 1);
      fake
        ..completeRead(const NativeReply(NativeStatus.cancelled, 0, null))
        ..completeWrite(const NativeReply(NativeStatus.cancelled, 0, null));
      await expectLater(write, throwsA(isA<SessionCancelled>()));
      expect(await stream.read(), isNull);
      expect(fake.closes, hasLength(1));
      expect(fake.freed, isEmpty);
      expect(lifetime.released, unorderedEquals([7, 9, 21]));
    });

    test('a session dropped without close can be collected', () async {
      final weak = await _dropped(fake, lifetime);
      await collectGarbageUntil(() => weak.target == null);
      expect(weak.target, isNull);
      expect(fake.closes, isEmpty);
      expect(lifetime.released, isEmpty);
    });

    test('a session with a background read of a FIN that never comes can be collected', () async {
      final weak = await _droppedAfterTerminal(fake, lifetime);
      await collectGarbageUntil(() => weak.target == null);
      expect(weak.target, isNull);
    });

    test('a peer close after the session was collected is ignored', () async {
      final weak = await _dropped(fake, lifetime);
      await collectGarbageUntil(() => weak.target == null);
      expect(weak.target, isNull);
      fake.completeClose(
        NativeReply(NativeStatus.peerClose, 0, _doneCapsule()),
      );
      await _flush();
      expect(fake.closes, isEmpty);
    });
  });

  // OT-SES-242: the four scenarios `client-reads-a-close-with-no-reason-as-going-away` (the application error code 0 and an empty
  // reason, or no capsule), `client-reads-a-done-close`, `client-reads-a-close-whose-reason-is-not-its-name` (going-away with the
  // reason `done`) and `client-reads-a-code-outside-the-table` (10).
  test('OT-SES-242 a close with code 0 and no reason is going-away, and a done close is done', () {
    expect(mapPeerClose(_capsule(0, '')), SessionCloseCode.goingAway);
    expect(mapPeerClose(_capsule(0, 'done')), SessionCloseCode.done);
  });

  test('OT-SES-242 a code of the table with a reason that is not its name, and a code outside the table, are protocol-violation', () {
    expect(
      mapPeerClose(_capsule(SessionCloseCode.goingAway.wire, 'done')),
      SessionCloseCode.protocolViolation,
    );
    expect(mapPeerClose(_capsule(10, 'x')), SessionCloseCode.protocolViolation);
    expect(mapPeerClose(_capsule(10, '')), SessionCloseCode.protocolViolation);
  });

  test('peer close bytes map the way the reference binding does', () {
    expect(
      mapPeerClose(Uint8List.fromList(const [0])),
      SessionCloseCode.goingAway,
    );
    expect(
      mapPeerClose(Uint8List.fromList(const [1, 0, 0, 0, 0])),
      SessionCloseCode.goingAway,
    );
    expect(mapPeerClose(_doneCapsule()), SessionCloseCode.done);
    expect(
      mapPeerClose(Uint8List.fromList(const [1, 0, 0, 0, 0, 0x78])),
      SessionCloseCode.protocolViolation,
    );
    expect(
      mapPeerClose(Uint8List.fromList(const [1, 0, 0, 0, 5, 0xFF])),
      SessionCloseCode.protocolViolation,
    );
  });
}

Future<DuplexSession> _open(
  FakeNative fake, {
  Uri? url,
  Duration? idleTimeout,
  Duration? keepAliveInterval,
  Duration? connectTimeout,
  Map<String, String>? headers,
  NativeLifetime lifetime = const NoNativeLifetime(),
}) => openNativeSession(
  url: url ?? Uri.parse('https://example.com/session'),
  codec: SessionCodecKind.messagePack,
  transport: fake,
  lifetime: lifetime,
  idleTimeout:
      idleTimeout ?? const Duration(seconds: SessionLimits.idleTimeoutSeconds),
  keepAliveInterval:
      keepAliveInterval ??
      const Duration(seconds: SessionLimits.keepAliveIntervalSeconds),
  connectTimeout: connectTimeout ?? const Duration(seconds: 15),
  headers: headers ?? const {},
);

Future<DuplexStream> _openStream(
  DuplexSession session,
  FakeNative fake,
  int handle,
) async {
  final opening = session.openStream();
  await _flush();
  fake.completeOpen(NativeReply(NativeStatus.ok, handle, null));
  return opening;
}

/// Writes the `END` of a request and completes the native write.
Future<void> _writeEnd(DuplexStream stream, FakeNative fake) async {
  final writing = stream.write(_endFrame());
  fake.completeWrite(const NativeReply(NativeStatus.ok, 0, null));
  await writing;
}

/// Reads one frame the core delivers ([delivered] holds [expected] first and may hold more).
Future<void> _readFrame(
  DuplexStream stream,
  FakeNative fake,
  Uint8List expected, {
  Uint8List? delivered,
}) async {
  final reading = stream.read();
  await _flush();
  fake.completeRead(NativeReply(NativeStatus.ok, 0, delivered ?? expected));
  expect(await reading, expected);
}

/// Opens a session, reads the terminal frame of a call (the stream then waits for the FIN in the background) and returns only
/// a weak reference to the session.
Future<WeakReference<DuplexSession>> _droppedAfterTerminal(
  FakeNative fake,
  NativeLifetime lifetime,
) async {
  final session = await _open(fake, lifetime: lifetime);
  final stream = await _openStream(session, fake, 21);
  await _readFrame(stream, fake, _endFrame());
  await _flush();
  return WeakReference(session);
}

/// Opens a session and returns only a weak reference to it. Nothing here keeps it reachable.
Future<WeakReference<DuplexSession>> _dropped(
  FakeNative fake,
  NativeLifetime lifetime,
) async {
  final session = await _open(fake, lifetime: lifetime);
  return WeakReference(session);
}

/// Records which handles were bound and released, in order. It frees nothing.
final class RecordingLifetime implements NativeLifetime {
  final Map<int, bool> bound = {};
  final List<int> released = [];
  final Expando<int> _handles = Expando<int>('handle');

  @override
  void bind(Finalizable owner, int handle, {required bool session}) {
    bound[handle] = session;
    _handles[owner] = handle;
  }

  @override
  void release(Finalizable owner) {
    final handle = _handles[owner];
    if (handle == null) {
      throw StateError('release of an owner that was never bound');
    }
    released.add(handle);
  }
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Uint8List _endFrame() => Uint8List.fromList(const [0x12, 0x00]);

Uint8List _capsule(int code, String reason) {
  final text = utf8.encode(reason);
  final bytes = ByteData(5 + text.length)
    ..setUint8(0, 1)
    ..setUint32(1, code);
  final out = bytes.buffer.asUint8List()..setRange(5, 5 + text.length, text);
  return out;
}

Uint8List _doneCapsule() =>
    Uint8List.fromList(const [1, 0, 0, 0, 0, 0x64, 0x6F, 0x6E, 0x65]);

Uint8List _i64(int value) {
  final data = ByteData(8)..setInt64(0, value, Endian.host);
  return data.buffer.asUint8List();
}

Map<String, String> _headerMap(Uint8List bytes) {
  final parts = utf8.decode(bytes).split('\u0000');
  final headers = <String, String>{};
  for (var i = 0; i + 1 < parts.length; i += 2) {
    headers[parts[i]] = parts[i + 1];
  }
  return headers;
}

final class FakeNative implements NativeTransport {
  var connectCalls = 0;
  final List<String> connectedUrls = [];
  var writes = 0;
  var cancelReads = 0;
  var cancelWrites = 0;
  var holdConnect = false;
  NativeReply? nextConnectReply;
  bool? allowAny;
  int? idleMs;
  int? keepAliveMs;
  int? connectTimeoutMs;
  Uint8List? headers;
  Completer<NativeReply>? connectHeld;
  Completer<NativeReply>? _closed;
  final List<Completer<NativeReply>> _reads = [];
  final List<Completer<NativeReply>> _writes = [];
  final List<Completer<NativeReply>> _opens = [];
  final List<Completer<NativeReply>> _resets = [];
  final List<(int, int, Uint8List)> closes = [];
  final List<(int, int)> resetArgs = [];
  final List<int> freed = [];

  /// Live handles, as the crate's table holds them: handle to its parent session (0 for a session).
  final Map<int, int> live = {};

  void completeRead(NativeReply reply) => _reads.removeAt(0).complete(reply);

  void completeWrite(NativeReply reply) => _writes.removeAt(0).complete(reply);

  void completeOpen(NativeReply reply) {
    if (reply.status == NativeStatus.ok) {
      live[reply.handle] = 7;
    }
    _opens.removeAt(0).complete(reply);
  }

  void completeReset(NativeReply reply) => _resets.removeAt(0).complete(reply);

  void completeClose(NativeReply reply) {
    final closed = _closed;
    if (closed != null && !closed.isCompleted) {
      closed.complete(reply);
    }
  }

  @override
  Future<NativeReply> connect({
    required String url,
    required String? connectHost,
    required Uint8List hashes,
    required bool allowAnyCertificate,
    required Uint8List headers,
    required int idleMs,
    required int keepAliveMs,
    required int connectTimeoutMs,
  }) {
    connectCalls++;
    connectedUrls.add(url);
    allowAny = allowAnyCertificate;
    this.idleMs = idleMs;
    this.keepAliveMs = keepAliveMs;
    this.connectTimeoutMs = connectTimeoutMs;
    this.headers = Uint8List.fromList(headers);
    if (holdConnect) {
      connectHeld = Completer<NativeReply>();
      return connectHeld!.future;
    }
    final scripted = nextConnectReply;
    if (scripted != null) {
      nextConnectReply = null;
      return Future<NativeReply>.value(scripted);
    }
    live
      ..[7] = 0
      ..[9] = 7;
    return Future<NativeReply>.value(NativeReply(NativeStatus.ok, 7, _i64(9)));
  }

  @override
  Future<NativeReply> waitClosed(int session) {
    _closed = Completer<NativeReply>();
    return _closed!.future;
  }

  @override
  Future<NativeReply> openBi(int session) {
    final completer = Completer<NativeReply>();
    _opens.add(completer);
    return completer.future;
  }

  @override
  Future<NativeReply> write(int stream, Uint8List bytes) {
    writes++;
    final completer = Completer<NativeReply>();
    _writes.add(completer);
    return completer.future;
  }

  @override
  Future<NativeReply> read(int stream) {
    final completer = Completer<NativeReply>();
    _reads.add(completer);
    return completer.future;
  }

  @override
  void finish(int stream) {}

  @override
  void cancelRead(int stream) => cancelReads++;

  @override
  void cancelWrite(int stream) => cancelWrites++;

  @override
  Future<NativeReply> reset(int stream, int code) {
    resetArgs.add((stream, code));
    if (!live.containsKey(stream)) {
      return Future<NativeReply>.value(
        NativeReply(NativeStatus.error, 0, utf8.encode('stream is closed')),
      );
    }
    final completer = Completer<NativeReply>();
    _resets.add(completer);
    return completer.future;
  }

  @override
  void streamFree(int stream) {
    freed.add(stream);
    live.remove(stream);
  }

  @override
  int close(int session, int code, Uint8List reason) {
    closes.add((session, code, Uint8List.fromList(reason)));
    if (live.remove(session) == null) {
      return NativeStatus.error;
    }
    live.removeWhere((_, parent) => parent == session);
    return NativeStatus.ok;
  }

  @override
  int handleCount() => 0;

  @override
  int get pending => _reads.length + _writes.length;
}
