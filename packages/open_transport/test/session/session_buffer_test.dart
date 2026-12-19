@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The per-session byte budget of OT-SES-930 and section 12 (issue 101): a frame a server holds to send is charged its
/// payload plus 64 bytes, and a session that would pass `sessionBufferBytes` closes `overloaded`. The queues of the client
/// channels of the hubs count toward it (OT-SES-613).
void main() {
  const push = 'v1/items/notify';
  const credit = MemoryDuplexPair.streamFrameCapacity;

  test('the option is at least one byte and at most 16 MiB, and defaults to 16 MiB (OT-SES-930)', () {
    expect(SessionOptions(maxSessions: 1).sessionBufferBytes, 16 * 1024 * 1024);
    expect(
      SessionOptions(maxSessions: 1, sessionBufferBytes: 1).validate,
      returnsNormally,
    );
    expect(SessionOptions(maxSessions: 1).validate, returnsNormally);
    for (final bad in [0, -1, 16 * 1024 * 1024 + 1]) {
      expect(
        SessionOptions(maxSessions: 1, sessionBufferBytes: bad).validate,
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            'sessionBufferBytes',
          ),
        ),
        reason: '$bad',
      );
    }
  });

  test('a server is refused at construction when the budget is above 16 MiB (scenario session-buffer-bytes-above-16-mib-refused)', () {
    expect(
      () => SessionHarness.create(sessionBufferBytes: 16 * 1024 * 1024 + 1),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.name,
          'name',
          'sessionBufferBytes',
        ),
      ),
    );
    expect(
      () => SessionHarness.create(sessionBufferBytes: 16 * 1024 * 1024 - 1),
      returnsNormally,
    );
  });

  for (final transport in SessionTransportKind.values) {
    group('the session byte budget on ${transport.name}', () {
      late SessionHarness harness;

      ClientPushWrite tick(int count) =>
          (codec, take) => ProtocolCodec.writeTick(codec, count, take);

      /// What one call of [tick] holds: its `PUSH` payload plus 64 bytes.
      int chargeOf(int count) {
        Uint8List? value;
        ProtocolCodec.writeTick(
          SessionCodecKind.messagePack,
          count,
          (bytes) => value = bytes,
        );
        Uint8List? payload;
        final reason = ProtocolCodec.writePush(
          SessionCodecKind.messagePack,
          push,
          value!,
          (bytes) => payload = bytes,
        );
        expect(reason, WireReason.none);
        return payload!.length + SessionLimits.frameHoldOverhead;
      }

      Future<DuplexStream> openChannelWith(
        int budget, {
        String token = 'member',
      }) async {
        harness = SessionHarness.startReady(
          transport: transport,
          withoutHandler: true,
          sessionBufferBytes: budget,
        );
        addTearDown(harness.dispose);
        await harness.handshake(token: token);
        final stream = await harness.openOperation('v1/items/client');
        await harness.writeEnd(stream);
        await pump();
        return stream;
      }

      /// Fills the transport (its credit) and one call more, which it has not taken: that call is the one the budget holds.
      Future<void> fillTransport() async {
        for (var i = 1; i <= credit + 1; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
          // The writer takes the call to the transport before the next is queued, so only the last stays held.
          await pump();
        }
      }

      test('a queued call is charged its payload plus 64 bytes: the call that lands on the budget is queued, one more closes the session overloaded (OT-SES-930)', () async {
        // Room for the call the transport has not taken, and four more: exactly five charges.
        final charge = chargeOf(1);
        await openChannelWith(5 * charge);
        await fillTransport();
        for (var i = 0; i < 4; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
            reason: 'call $i fits',
          );
        }
        // Exactly 5 charges are held, which is the whole budget: a sixth does not fit.
        expect(
          await harness.server.push(push, tick(9)),
          ClientPushResult.closed,
        );
        await harness.waitClosed(SessionCloseCode.overloaded);
      });

      test('one byte under five charges: the fifth call that lands there does not fit, and the session closes overloaded (OT-SES-930)', () async {
        final charge = chargeOf(1);
        await openChannelWith(5 * charge - 1);
        await fillTransport();
        for (var i = 0; i < 3; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        expect(
          await harness.server.push(push, tick(9)),
          ClientPushResult.closed,
        );
        await harness.waitClosed(SessionCloseCode.overloaded);
      });

      test('the budget of a channel that ended at its deadline is returned: the next channel can fill a whole queue again, and a charge that was not returned would fail it (OT-SES-944, 930)', () async {
        final charge = chargeOf(1);
        // Every call is the same size, so the budget is exact: one full queue (1,024 calls) and less than one charge more.
        final stream = await openChannelWith(
          SessionLimits.clientChannelQueueCalls * charge + charge - 1,
        );
        await fillTransport();
        var queued = 0;
        for (var i = 0; i < SessionLimits.clientChannelQueueCalls; i++) {
          if (await harness.server.push(push, tick(1)) ==
              ClientPushResult.closed) {
            break;
          }
          queued++;
        }
        expect(queued, SessionLimits.clientChannelQueueCalls - 1);
        expect(harness.server.closeCode, isNull);
        // The peer takes nothing: the channel ends at the deadline of OT-SES-944 and drops its queue.
        harness.time.advance(const Duration(seconds: 6));
        await pump();
        await pump();
        expect(stream.peerReset, StreamResetCode.internalError);
        final again = await harness.openOperation('v1/items/client');
        await harness.writeEnd(again);
        await pump();
        await fillTransport();
        for (var i = 0; i < queued; i++) {
          expect(
            await harness.server.push(push, tick(1)),
            ClientPushResult.queued,
            reason:
                'call $i: what the first channel held, the call in flight included, was returned',
          );
        }
        expect(harness.server.closeCode, isNull);
      });

      test('the budget is returned when the calls are written: a client that reads keeps the session under it (OT-SES-930)', () async {
        final charge = chargeOf(1);
        final stream = await openChannelWith(3 * charge + 1);
        for (var round = 0; round < 5; round++) {
          for (var i = 0; i < 3; i++) {
            expect(
              await harness.server.push(push, tick(i)),
              ClientPushResult.queued,
            );
          }
          for (var i = 0; i < 3; i++) {
            final frame = await harness.readStream(stream);
            expect(frame?.type, FrameType.push);
          }
          await pump();
        }
        expect(harness.server.closeCode, isNull);
      });

      test('the budget of a queue that is dropped is returned: a channel that the client resets frees what it held (OT-SES-930)', () async {
        final charge = chargeOf(1);
        final stream = await openChannelWith(3 * charge + 1);
        await fillTransport();
        for (var i = 0; i < 2; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        // Three charges are held (one in flight, two queued): the channel is reset, and a new channel can hold them again.
        await stream.reset(StreamResetCode.cancel);
        await pump();
        await pump();
        final again = await harness.openOperation('v1/items/client');
        await harness.writeEnd(again);
        await pump();
        await fillTransport();
        for (var i = 0; i < 2; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
        }
        expect(harness.server.closeCode, isNull);
      });

      test('the channels of several hubs share the budget of the session (OT-SES-613, 930)', () async {
        final charge = chargeOf(1);
        // Room for the two calls that the transports of two channels have not taken, and two more in all.
        // Both hubs: items needs `member`, alerts needs `admin`.
        await openChannelWith(4 * charge + 1, token: 'member-promoted');
        final other = await harness.openOperation('v1/alerts/client');
        await harness.writeEnd(other);
        await pump();
        const alerts = 'v1/alerts/alert';
        for (var i = 1; i <= credit + 1; i++) {
          expect(
            await harness.server.push(push, tick(i)),
            ClientPushResult.queued,
          );
          expect(
            await harness.server.push(alerts, tick(i)),
            ClientPushResult.queued,
          );
          await pump();
        }
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.queued,
        );
        expect(
          await harness.server.push(alerts, tick(1)),
          ClientPushResult.queued,
        );
        expect(
          await harness.server.push(push, tick(1)),
          ClientPushResult.closed,
          reason: 'the session holds four charges: the budget, not a channel, is full',
        );
        await harness.waitClosed(SessionCloseCode.overloaded);
      });
    });
  }
}
