// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || browser')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';

/// The browser `WebSocket` played by the test.
final class FakeBrowserSocket implements BrowserSocket {
  final StreamController<BrowserSocketEvent> _events =
      StreamController<BrowserSocketEvent>();

  /// The messages the page sent.
  final List<Uint8List> sent = [];

  /// The `close` calls: the code (null for `close()` with no arguments) and the reason.
  final List<(int?, String)> closes = [];

  bool _open = true;

  @override
  Stream<BrowserSocketEvent> get events => _events.stream;

  @override
  String get protocol => 'opentransport.msgpack.v1';

  @override
  void send(Uint8List message) {
    if (!_open) {
      throw StateError('InvalidStateError');
    }
    sent.add(Uint8List.fromList(message));
  }

  @override
  void close(int? code, String reason) => closes.add((code, reason));

  /// The browser reports [event].
  void report(BrowserSocketEvent event) {
    if (event is BrowserSocketClosed) {
      _open = false;
    }
    _events.add(event);
  }
}

void main() {
  late FakeBrowserSocket socket;
  late BrowserWebSocketPort port;
  late StreamIterator<WebSocketEvent> events;

  setUp(() {
    socket = FakeBrowserSocket();
    port = BrowserWebSocketPort(socket);
    events = StreamIterator(port.events);
  });

  test('a page sees no ping or pong, so the silence close is not armed', () {
    expect(port.observesControlFrames, isFalse);
  });

  test(
    'a binary message is WebSocketBinary and a text message is WebSocketText',
    () async {
      socket
        ..report(const BrowserSocketOpened())
        ..report(BrowserSocketMessage(Uint8List.fromList([1, 2])))
        ..report(const BrowserSocketMessage(null));
      expect(await events.moveNext(), isTrue);
      expect((events.current as WebSocketBinary).bytes, [1, 2]);
      expect(await events.moveNext(), isTrue);
      expect(events.current, isA<WebSocketText>());
    },
  );

  for (final code in [1005, 1006]) {
    test(
      'a close the page reads as $code is a close with no status code',
      () async {
        socket.report(BrowserSocketClosed(code, 'ignored'));
        expect(await events.moveNext(), isTrue);
        final closed = events.current as WebSocketClosed;
        expect(closed.code, isNull);
        expect(closed.reason, isEmpty);
        expect(
          await events.moveNext(),
          isFalse,
          reason: 'one close, then the end',
        );
      },
    );
  }

  test('a session close code is passed on with its reason', () async {
    socket.report(const BrowserSocketClosed(4003, 'unauthenticated'));
    expect(await events.moveNext(), isTrue);
    final closed = events.current as WebSocketClosed;
    expect(closed.code, 4003);
    expect(closed.reason, 'unauthenticated');
  });

  test('close with no code calls close() with no arguments; a second close does nothing', () async {
    await port.close(null, '');
    await port.close(1000, 'done');
    expect(socket.closes, [(null, '')]);
  });

  test('a send after the close or after the browser refused it fails WebSocketSendFailed', () async {
    await port.send(Uint8List.fromList([7]));
    expect(socket.sent, hasLength(1));
    socket.report(const BrowserSocketClosed(1006, ''));
    await events.moveNext();
    await expectLater(
      port.send(Uint8List(1)),
      throwsA(isA<WebSocketSendFailed>()),
    );
  });

  test('bound to a session, a 1006 close is going-away and a session close sends its code', () async {
    final other = FakeBrowserSocket();
    final duplex = bindWebSocketSession(
      port: BrowserWebSocketPort(other),
      codec: SessionCodecKind.messagePack,
    );
    final stream = await duplex.openStream();
    await stream.write(
      FrameBytes.encode(SessionFrame(FrameType.open, Uint8List(1))),
    );
    expect(other.sent.single.first, 1, reason: 'stream id 1');
    other.report(const BrowserSocketClosed(1006, ''));
    await duplex.whenClosed;
    expect(duplex.closeCode, SessionCloseCode.goingAway);

    final third = FakeBrowserSocket();
    final closing = bindWebSocketSession(
      port: BrowserWebSocketPort(third),
      codec: SessionCodecKind.messagePack,
    );
    await closing.close(SessionCloseCode.unauthenticated);
    expect(third.closes, [(4003, 'unauthenticated')]);
  });
}
