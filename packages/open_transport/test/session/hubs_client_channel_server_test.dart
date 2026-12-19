@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/forwarding_session.dart';
import 'support/harness.dart';

/// The scenarios of `conformance/scenarios/hubs.json` whose subject is the server and that are about the client
/// channel (OT-SES-310, 312, 313, 320, 610 to 612), step by step against the session server on both transports. The
/// operations are those of the desk catalog of the harness: `v1/items/client` (role `member`), `v1/alerts/client`
/// (role `admin`), `v1/public/client` (deny-all `[]`) and no channel for `v1/boards`, which declares no push.
///
/// `client-channel-too-slow` and the server half of `client-channel-push-before-ready` (OT-SES-613) are walked in
/// `client_channel_host_test.dart`: the queue of a hub's calls is the client channel host of the session server.
void main() {
  for (final transport in SessionTransportKind.values) {
    group('hubs.json client channel, server side, on ${transport.name}', () {
      test('client-channel-second-open: an OPEN while a channel is open is 409 client-already-open (OT-SES-313)', () async {
        final handler = _ChannelServer(hold: true);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        addTearDown(handler.release);
        await harness.handshake();
        final first = await harness.openOperation('v1/items/client');
        await harness.writeEnd(first);
        await handler.entered.future.timeout(const Duration(seconds: 2));

        final second = await harness.openOperation('v1/items/client');
        await harness.writeEnd(second);
        final frame = await harness.readStream(second);
        expect(frame?.type, FrameType.problem);
        final problem = harness.readProblem(frame!);
        expect(problem.status, 409);
        expect(problem.title, 'client-already-open');
        // OT-SES-332: a PROBLEM before the client's END is followed by a reset with `cancel` (the PROBLEM is read first).
        expect(second.peerReset, StreamResetCode.cancel);
        expect(
          handler.entries,
          1,
          reason: 'the second OPEN never reached the handler',
        );
        expect(harness.server.closeCode, isNull);
      });

      test('client-channel-cancel-then-reopen: after a reset the channel opens again and carries the later calls (OT-SES-612)', () async {
        final handler = _ChannelServer(hold: true);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        addTearDown(handler.release);
        await harness.handshake();
        final first = await harness.openOperation('v1/items/client');
        await harness.writeEnd(first);
        await handler.entered.future.timeout(const Duration(seconds: 2));
        // The scenario ends the channel with a reset and no FIN; a reset after the client's FIN does not reach the handler
        // (issue 98). The WebSocket mapping of the scenario also has the server answer with `RESET cancel`: that is a step of
        // the binding, which the in-memory duplex does not have.
        await first.reset(StreamResetCode.cancel);
        await handler.ended.future.timeout(const Duration(seconds: 2));

        final second = await harness.openOperation('v1/items/client');
        await harness.writeEnd(second);
        final frame = await harness.readStream(second);
        expect(frame?.type, FrameType.push);
        expect(handler.entries, 2);
      });

      test('a reset after END and FIN, as SessionClient.openClientChannel sends them, cancels the call and frees the channel (OT-SES-501, 612) (issue 98)', () async {
        final handler = _ChannelServer(hold: true);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        addTearDown(handler.release);
        await harness.handshake();
        final first = await harness.openOperation('v1/items/client');
        await harness.writeEnd(first);
        await first.finish();
        await handler.entered.future.timeout(const Duration(seconds: 2));
        await pump();
        expect(
          handler.ended.isCompleted,
          isFalse,
          reason: 'a FIN is no cancel',
        );
        await first.reset(StreamResetCode.cancel);
        await handler.ended.future.timeout(const Duration(seconds: 2));

        final second = await harness.openOperation('v1/items/client');
        await harness.writeEnd(second);
        final frame = await harness.readStream(second);
        expect(
          frame?.type,
          FrameType.push,
          reason: 'no 409: the channel is free',
        );
        expect(handler.entries, 2);
      });

      test('a channel that its binding refused after the END ends the call and frees the channel, so the reopen is served and a push is closed (OT-SES-330, 612) (issue 98)', () async {
        late _RefusableSession wrapped;
        final handler = _ChannelServer(hold: true);
        final harness = SessionHarness.create(
          transport: transport,
          handler: handler,
          wrapServer: (server) => wrapped = _RefusableSession(server),
        );
        harness.server.start();
        addTearDown(harness.dispose);
        addTearDown(handler.release);
        await harness.handshake();
        final first = await harness.openOperation('v1/items/client');
        await harness.writeEnd(first);
        await handler.entered.future.timeout(const Duration(seconds: 2));
        // The binding refuses the stream after the END: its read ends null with a refusal, not a peer reset.
        wrapped.refuseChannels();
        await handler.ended.future.timeout(const Duration(seconds: 2));
        final second = await harness.openOperation('v1/items/client');
        await harness.writeEnd(second);
        expect((await harness.readStream(second))?.type, FrameType.push);
        expect(handler.entries, 2);
      });

      test('client-channel-forbidden: a principal without the roles of the hub gets 403 forbidden (OT-SES-312) (a guard: the old server passes it)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/alerts/client');
        await harness.writeEnd(stream);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.problem);
        final problem = harness.readProblem(frame!);
        expect(problem.status, 403);
        expect(problem.title, 'forbidden');
        expect(stream.peerReset, StreamResetCode.cancel);
        expect(handler.entries, 0);
      });

      test('client-channel-empty-roles-forbidden: an authenticated admin is 403 on the public channel (OT-SES-312, 612)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake(token: 'admin');
        final stream = await harness.openOperation('v1/public/client');
        await harness.writeEnd(stream);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.problem);
        final problem = harness.readProblem(frame!);
        expect(problem.status, 403);
        expect(problem.title, 'forbidden');
        expect(handler.entries, 0);
      });

      test('client-channel-empty-roles-unauthenticated: an anonymous session is 401 on the public channel (OT-SES-316)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
          allowAnonymous: true,
        );
        addTearDown(harness.dispose);
        await harness.handshake(token: null);
        final stream = await harness.openOperation('v1/public/client');
        await harness.writeEnd(stream);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.problem);
        final problem = harness.readProblem(frame!);
        expect(problem.status, 401);
        expect(problem.title, 'unauthenticated');
        expect(handler.entries, 0);
      });

      test('client-channel-with-role: a principal that holds the role gets the pushes (OT-SES-312, 611) (a guard: the old server passes it)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake(token: 'admin');
        final stream = await harness.openOperation('v1/alerts/client');
        await harness.writeEnd(stream);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.push);
        expect(handler.lastKey, 'v1/alerts/client');
      });

      test('client-channel-of-hub-without-push: a hub with no push has no channel, 404 unknown-operation (OT-SES-310) (a guard: the old server passes it)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/boards/client');
        await harness.writeEnd(stream);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.problem);
        final problem = harness.readProblem(frame!);
        expect(problem.status, 404);
        expect(problem.title, 'unknown-operation');
        expect(handler.entries, 0);
      });

      test('client-channel-message-refused: the client channel takes no MESSAGE, the stream is reset frame-error (OT-SES-320)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/client');
        await stream.write(
          FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(0))),
        );
        await harness.waitPeerReset(stream, StreamResetCode.frameError);
        expect(handler.entries, 0);
        expect(
          harness.server.closeCode,
          isNull,
          reason: 'the stream is refused, not the session',
        );
      });

      test('hub-state-per-session: a channel of another session is not the open channel of this one (OT-SES-600, 612) (a guard: the old server passes it)', () async {
        final first = _ChannelServer(hold: true);
        final one = SessionHarness.startReady(
          transport: transport,
          handler: first,
        );
        addTearDown(one.dispose);
        addTearDown(first.release);
        await one.handshake();
        await one.writeEnd(await one.openOperation('v1/items/client'));
        await first.entered.future.timeout(const Duration(seconds: 2));
        // The scenario closes the first session before it connects again; its channel is open until then.
        await one.duplex.client.close(SessionCloseCode.done);
        await one.duplex.server.whenClosed.timeout(const Duration(seconds: 2));

        final second = _ChannelServer();
        final other = SessionHarness.startReady(
          transport: transport,
          handler: second,
        );
        addTearDown(other.dispose);
        await other.handshake();
        final stream = await other.openOperation('v1/items/client');
        await other.writeEnd(stream);
        expect((await other.readStream(stream))?.type, FrameType.push);
        expect(second.entries, 1);
      });

      test('a frame after END resets the stream frame-error and cancels the call (OT-SES-330, 105)', () async {
        final handler = _ChannelServer(hold: true);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        addTearDown(handler.release);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/client');
        await harness.writeEnd(stream);
        await handler.entered.future.timeout(const Duration(seconds: 2));
        await stream.write(
          FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(0))),
        );
        await harness.waitPeerReset(stream, StreamResetCode.frameError);
        await handler.ended.future.timeout(const Duration(seconds: 2));
      });

      test('a channel whose client direction finishes without END is reset frame-error and can be opened again (OT-SES-320, 330)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/client');
        await stream.finish();
        await harness.waitPeerReset(stream, StreamResetCode.frameError);
        expect(handler.entries, 0);

        final again = await harness.openOperation('v1/items/client');
        await harness.writeEnd(again);
        expect((await harness.readStream(again))?.type, FrameType.push);
      });

      test('a frame over the limit instead of END resets the stream too-large (OT-SES-340)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/client');
        await stream.write(
          FrameBytes.encode(
            SessionFrame(
              FrameType.message,
              Uint8List(SessionLimits.messagePayload + 1),
            ),
          ),
        );
        await harness.waitPeerReset(stream, StreamResetCode.tooLarge);
        expect(handler.entries, 0);
      });

      test('a frame over the limit after END resets the stream too-large (OT-SES-340)', () async {
        final handler = _ChannelServer(hold: true);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        addTearDown(handler.release);
        await harness.handshake();
        final stream = await harness.openOperation('v1/items/client');
        await harness.writeEnd(stream);
        await handler.entered.future.timeout(const Duration(seconds: 2));
        await stream.write(
          FrameBytes.encode(
            SessionFrame(
              FrameType.message,
              Uint8List(SessionLimits.messagePayload + 1),
            ),
          ),
        );
        await harness.waitPeerReset(stream, StreamResetCode.tooLarge);
        await handler.ended.future.timeout(const Duration(seconds: 2));
      });

      test('a handler that throws frees the channel for the next OPEN (OT-SES-612)', () async {
        final handler = _ChannelServer(throwFirst: true);
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
          onHostFault: (_, _) {},
        );
        addTearDown(harness.dispose);
        await harness.handshake();
        final first = await harness.openOperation('v1/items/client');
        await harness.writeEnd(first);
        expect((await harness.readStream(first))?.type, FrameType.problem);

        final second = await harness.openOperation('v1/items/client');
        await harness.writeEnd(second);
        expect((await harness.readStream(second))?.type, FrameType.push);
      });

      test('a refresh that removes the role while the END is awaited is judged: 403, no handler (OT-SES-312, 253)', () async {
        final handler = _ChannelServer();
        final harness = SessionHarness.startReady(
          transport: transport,
          handler: handler,
        );
        addTearDown(harness.dispose);
        await harness.handshake(token: 'member-promoted');
        final stream = await harness.openOperation('v1/alerts/client');
        await pump();
        harness.time.advance(const Duration(seconds: 6));
        await harness.writeRefresh('member-renewed');
        expect((await harness.readControl())?.type, FrameType.refreshed);
        await harness.writeEnd(stream);
        final frame = await harness.readStream(stream);
        expect(frame?.type, FrameType.problem);
        expect(harness.readProblem(frame!).status, 403);
        // The END was read, so no reset follows the PROBLEM (OT-SES-332).
        expect(stream.peerReset, isNull);
        expect(handler.entries, 0);
      });
    });
  }
}

/// The application behind the client channels: it makes one call on the channel it is given. With [hold] it then keeps
/// the call open until [release], and [ended] completes when a held call returns.
final class _ChannelServer implements OperationHandler {
  _ChannelServer({this.hold = false, this.throwFirst = false});

  final bool hold;

  /// Whether the first call throws.
  final bool throwFirst;

  /// How many calls were handed to the handler.
  int entries = 0;
  String? lastKey;

  /// Completes when the first call was entered.
  final Completer<void> entered = Completer<void>();

  /// Completes when a held call returns.
  final Completer<void> ended = Completer<void>();

  /// Completes to let held calls return.
  final Completer<void> _released = Completer<void>();

  /// Lets held calls return.
  void release() {
    if (!_released.isCompleted) {
      _released.complete();
    }
  }

  @override
  Future<void> handle(OperationCall operation) async {
    entries++;
    lastKey = operation.operation.key;
    if (!entered.isCompleted) {
      entered.complete();
    }
    if (throwFirst && entries == 1) {
      throw StateError('the hub failed');
    }
    Uint8List? payload;
    final reason = ProtocolCodec.writeTick(
      operation.codec,
      1,
      (bytes) => payload = bytes,
    );
    expect(reason, WireReason.none);
    final push = operation.operation.key == 'v1/alerts/client'
        ? 'v1/alerts/alert'
        : 'v1/items/notify';
    if (entries == 1 && hold) {
      try {
        await Future.any([_released.future, operation.cancellation]);
      } finally {
        if (!ended.isCompleted) {
          ended.complete();
        }
      }
      return;
    }
    await operation.writePush(push, payload!);
    await operation.writeEnd();
  }
}

/// A server-side session whose accepted streams can be made to end their read null with a [DuplexStream.refusal], as a
/// binding does that refuses a frame of the stream.
final class _RefusableSession extends ForwardingDuplexSession {
  _RefusableSession(super.inner);

  final List<_RefusableStream> _streams = [];

  @override
  Stream<DuplexStream> acceptStreams() => inner.acceptStreams().map((stream) {
    final wrapped = _RefusableStream(stream);
    _streams.add(wrapped);
    return wrapped;
  });

  /// Makes the pending and the next reads of every accepted stream end null with the refusal `frame-error`.
  void refuseChannels() {
    for (final stream in _streams) {
      stream.refuse();
    }
  }
}

final class _RefusableStream extends ForwardingDuplexStream {
  _RefusableStream(super.inner);

  StreamResetCode? _refusal;
  final Completer<void> _refused = Completer<void>();

  void refuse() {
    _refusal = StreamResetCode.frameError;
    if (!_refused.isCompleted) {
      _refused.complete();
    }
  }

  @override
  StreamResetCode? get refusal => _refusal;

  @override
  Future<Uint8List?> read() async {
    final winner = await Future.any<Object?>([
      super.read(),
      _refused.future.then<Object?>((_) => const _Refused()),
    ]);
    return winner is _Refused ? null : winner as Uint8List?;
  }
}

final class _Refused {
  const _Refused();
}
