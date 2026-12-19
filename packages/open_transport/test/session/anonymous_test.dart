@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/fixture_validator.dart';
import 'support/harness.dart';

/// OT-SES-226: an anonymous session, opted into by the server (OpenTransport.NET PR 170).
void main() {
  for (final transport in SessionTransportKind.values) {
    group('anonymous-session on ${transport.name}', () {
      test('the scenario: a null token, the credential cap, OPEN 401, REFRESH closes', () async {
        final validator = _CountingValidator();
        final harness = SessionHarness.startReady(
          transport: transport,
          allowAnonymous: true,
          validator: validator,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate(null);
        expect((await harness.readControl())?.type, FrameType.hello);
        final authenticated = await harness.readControl();
        expect(authenticated?.type, FrameType.authenticated);
        expect(
          harness.readAuthenticated(authenticated!).expiresInMicroseconds,
          3600000000,
        );
        await pump();
        expect(harness.server.isReady, isTrue);
        expect(harness.server.principal, isNull);
        expect(validator.calls, 0, reason: 'a null token is never validated');

        for (var i = 0; i < 2; i++) {
          final stream = await harness.openGet();
          await harness.writeEnd(stream);
          final problem = await harness.readStream(stream);
          expect(problem?.type, FrameType.problem);
          final body = harness.readProblem(problem!);
          expect(body.status, 401);
          expect(body.title, 'unauthenticated');
          expect(harness.server.closeCode, isNull);
        }

        await harness.writeRefresh('member');
        await harness.waitClosed(SessionCloseCode.protocolViolation);
        expect(validator.calls, 0);
      });

      test('OT-SES-226 expiresIn is the cap and the expiry is the cap after the send, not after the accept', () async {
        final hold = Completer<void>();
        final harness = SessionHarness.startReady(
          transport: transport,
          allowAnonymous: true,
          holdAuthentication: hold.future,
        );
        addTearDown(harness.dispose);
        await harness.writeHello();
        await harness.writeAuthenticate(null);
        expect((await harness.readControl())?.type, FrameType.hello);
        await pump();
        harness.time.advance(const Duration(seconds: 7));
        hold.complete();
        final authenticated = await harness.readControl();
        expect(authenticated?.type, FrameType.authenticated);
        expect(
          harness.readAuthenticated(authenticated!).expiresInMicroseconds,
          3600000000,
        );
        expect(
          harness.server.expiry,
          harnessStart.add(const Duration(hours: 1, seconds: 7)),
        );
      });

      test(
        'without the opt-in a null token is refused and not validated',
        () async {
          final validator = _CountingValidator();
          final harness = SessionHarness.startReady(
            transport: transport,
            validator: validator,
          );
          addTearDown(harness.dispose);
          await harness.writeHello();
          await harness.writeAuthenticate(null);
          expect((await harness.readControl())?.type, FrameType.hello);
          final problem = await harness.readControl();
          expect(problem?.type, FrameType.problem);
          expect(harness.readProblem(problem!).status, 401);
          await harness.waitClosed(SessionCloseCode.unauthenticated);
          expect(validator.calls, 0);
        },
      );

      test(
        'an anonymous session closes auth-expired at the cap plus the grace',
        () async {
          final harness = SessionHarness.startReady(
            transport: transport,
            allowAnonymous: true,
          );
          addTearDown(harness.dispose);
          await harness.handshake(token: null);
          harness.time.advance(const Duration(hours: 1, seconds: 4));
          await pump();
          expect(harness.server.closeCode, isNull);
          harness.time.advance(const Duration(seconds: 1));
          await harness.waitClosed(SessionCloseCode.authExpired);
        },
      );

      test('anonymous-operation: Welcome is served with no principal; Get and the items channel are 401', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          allowAnonymous: true,
        );
        addTearDown(harness.dispose);
        await harness.handshake(token: null);
        expect(harness.server.principal, isNull);

        final welcome = await harness.openOperation('v1/public/welcome');
        await harness.writeEnd(welcome);
        final message = await harness.readStream(welcome);
        expect(message?.type, FrameType.message);
        expect((await harness.readStream(welcome))?.type, FrameType.end);
        expect(harness.handler.lastPrincipal, isNull);
        expect(harness.handler.entered.isCompleted, isTrue);

        final get = await harness.openGet();
        await harness.writeEnd(get);
        final getProblem = harness.readProblem(
          (await harness.readStream(get))!,
        );
        expect(getProblem.status, 401);
        expect(getProblem.title, 'unauthenticated');

        final channel = await harness.openOperation('v1/items/client');
        await harness.writeEnd(channel);
        final channelProblem = harness.readProblem(
          (await harness.readStream(channel))!,
        );
        expect(channelProblem.status, 401);
        expect(channelProblem.title, 'unauthenticated');
        expect(harness.server.closeCode, isNull);
      });

      test(
        'anonymous-operation-on-authenticated-session: a member calls Welcome',
        () async {
          final harness = SessionHarness.startReady(transport: transport);
          addTearDown(harness.dispose);
          await harness.handshake();
          final welcome = await harness.openOperation('v1/public/welcome');
          await harness.writeEnd(welcome);
          expect((await harness.readStream(welcome))?.type, FrameType.message);
          expect((await harness.readStream(welcome))?.type, FrameType.end);
          expect(harness.handler.lastPrincipal?.subject, 's1');
        },
      );

      test('a client with no token provider sends a null token and never refreshes', () async {
        final harness = SessionHarness.startReady(
          transport: transport,
          allowAnonymous: true,
        );
        addTearDown(harness.dispose);
        final client = SessionClient(
          transport: harness.duplex.client,
          options: SessionClientOptions(
            catalogVersion: '2.1',
            clock: harness.time,
          ),
          tokens: null,
        );
        addTearDown(client.dispose);
        await client.handshake();
        expect(client.lifetime, const Duration(hours: 1));
        expect(harness.server.principal, isNull);
        await expectLater(client.refreshAuthentication(), throwsStateError);
        // Auto-refresh is on in the options, but nothing is scheduled: a REFRESH would close the
        // session protocol-violation (OT-SES-250).
        harness.time.advance(const Duration(minutes: 59));
        await pump();
        expect(harness.server.closeCode, isNull);
        final stream = await client.openCall(
          Open('v1/items/get/{id}', [
            OpenParameter('id', UuidSlotValue(itemId)),
          ]),
        );
        await stream.write(FrameBytes.encode(SessionFrame.end));
        await stream.finish();
        final problem = await SessionFrames.read(stream, client.transport);
        expect(problem.frame?.type, FrameType.problem);
        expect(client.closeCode, isNull);
      });
    });
  }
}

final class _CountingValidator implements CredentialValidator {
  final FixtureValidator _inner = FixtureValidator();
  int calls = 0;

  @override
  Future<CredentialValidation> validate(String token, DateTime now) {
    calls++;
    return _inner.validate(token, now);
  }
}
