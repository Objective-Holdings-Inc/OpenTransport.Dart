// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The client side of the scenarios `client-channel-push`, `client-channel-push-before-ready` and
/// `push-of-another-operation` of `conformance/scenarios/hubs.json` (OT-SES-610 to 613, OT-SES-342), step by step on both
/// transports and both codecs. The peer is the session server of the harness with a handler that plays the `app` steps of
/// side `server` that come after the OPEN; the client under test is [SessionClient] and its channel.
///
/// What the hub does before a channel is ready (a call made before the OPEN is never queued, OT-SES-613) is the
/// server's half of `client-channel-push-before-ready`: the hub is the application's, and the session server has no
/// channel before the OPEN to hold a call, so that half is classified in `conformance_test.dart`.
void main() {
  for (final transport in SessionTransportKind.values) {
    for (final codec in SessionCodecKind.values) {
      group(
        'hubs.json client channel on ${transport.name} with ${codec.name}',
        () {
          test('client-channel-push: OPEN with no parameters, END; each call is one PUSH, in the order sent', () async {
            final handler = _ChannelHandler(
              pushes: [
                _Push('v1/items/notify', 1),
                _Push('v1/items/notify', 2),
              ],
            );
            final rig = await _Rig.ready(transport, codec, handler);
            final channel = await rig.openChannel();
            expect(await rig.readPushes(channel), [
              _expected(codec, 'v1/items/notify', 1),
              _expected(codec, 'v1/items/notify', 2),
            ]);
            expect(handler.openParameters, isEmpty);
            expect(rig.client.closeCode, isNull);
          });

          test('client-channel-push-before-ready, client half: OPEN, END, then the one push made after the END', () async {
            // The first call of the scenario is made before the OPEN and has no channel to go to; the handler is entered
            // by the OPEN and makes only the second call, so the client must read exactly that one.
            final handler = _ChannelHandler(
              pushes: [_Push('v1/items/notify', 2)],
            );
            final rig = await _Rig.ready(transport, codec, handler);
            final channel = await rig.openChannel();
            expect(await rig.readPushes(channel), [
              _expected(codec, 'v1/items/notify', 2),
            ]);
          });

          test('push-of-another-operation: a PUSH that names a non-push operation resets frame-error', () async {
            final handler = _ChannelHandler(
              pushes: [_Push('v1/items/get/{id}', 1)],
              holdOpen: true,
            );
            addTearDown(handler.release.complete);
            final rig = await _Rig.ready(transport, codec, handler);
            final channel = await rig.openChannel();
            final read = await channel.read();
            expect(read.refused, isTrue);
            // The client's reset has completed, and with it the code is set on the server's end of the stream.
            expect(handler.stream!.peerReset, StreamResetCode.frameError);
            expect(
              rig.client.closeCode,
              isNull,
              reason: 'the stream is refused, not the session',
            );
          });
        },
      );
    }
  }
}

/// A server push of [operation] with the tick [count] as its value.
final class _Push {
  _Push(this.operation, this.count);

  final String operation;
  final int count;
}

/// A push as the client reads it: the operation and the bytes of the value, in hex so that two compare by value.
typedef _ReadPush = ({String operation, String value});

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

/// The push of [operation] with the tick [count], as the client must read it in [codec].
_ReadPush _expected(SessionCodecKind codec, String operation, int count) =>
    (operation: operation, value: _hex(_tick(codec, count)));

Uint8List _tick(SessionCodecKind codec, int count) {
  Uint8List? bytes;
  final reason = ProtocolCodec.writeTick(codec, count, (b) => bytes = b);
  expect(reason, WireReason.none);
  return bytes!;
}

/// The server's application: on the client channel it makes the calls of [pushes]; with [holdOpen] it then keeps the call
/// open until [release], so that the test can read the stream the client reset.
final class _ChannelHandler implements OperationHandler {
  _ChannelHandler({required this.pushes, this.holdOpen = false});

  final List<_Push> pushes;
  final bool holdOpen;

  /// Completes to let a held call return.
  final Completer<void> release = Completer<void>();

  /// The server's end of the stream of the call, once the handler was entered.
  DuplexStream? stream;

  /// The parameters of the OPEN that the handler was entered with.
  late List<OpenParameter> openParameters;

  @override
  Future<void> handle(OperationCall operation) async {
    openParameters = operation.open.parameters;
    stream = operation.stream;
    if (operation.operation.key != 'v1/items/client') {
      await operation.writeEnd();
      return;
    }
    for (final push in pushes) {
      await operation.writePush(
        push.operation,
        _tick(operation.codec, push.count),
      );
    }
    if (holdOpen) {
      await release.future;
      return;
    }
    await operation.writeEnd();
  }
}

/// A client past its handshake against the harness server.
final class _Rig {
  _Rig._(this.harness, this.client);

  final SessionHarness harness;
  final SessionClient client;

  static Future<_Rig> ready(
    SessionTransportKind transport,
    SessionCodecKind codec,
    _ChannelHandler handler,
  ) async {
    final harness = SessionHarness.startReady(
      transport: transport,
      codec: codec,
      handler: handler,
    );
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
    return _Rig._(harness, client);
  }

  Future<SessionClientChannel> openChannel() =>
      client.openClientChannel('v1/items/client', {'v1/items/notify'});

  /// The pushes of the channel up to its END. A channel that finishes without an END fails the test.
  Future<List<_ReadPush>> readPushes(SessionClientChannel channel) async {
    final pushes = <_ReadPush>[];
    while (true) {
      final frame = (await channel.read()).frame;
      expect(frame, isNotNull, reason: 'the channel ended without an END');
      if (frame!.type == FrameType.end) {
        return pushes;
      }
      expect(frame.type, FrameType.push);
      final push = ProtocolCodec.readPush(channel.codec, frame.payload).value!;
      pushes.add((operation: push.operation, value: _hex(push.value)));
    }
  }
}
