@TestOn('vm || wasm')
library;

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

void main() {
  const mount = 'desk/.well-known/desk';
  const origins = ['https://app.example'];
  const msgpack = [ProtocolTokens.messagePack];

  SessionConnectResponse accept({
    required SessionTransportKind transport,
    required String target,
    List<String> offered = msgpack,
    String? origin,
    bool hasAuthorizationHeader = false,
    SessionSlots? slots,
  }) => SessionConnect.accept(
    request: SessionConnectRequest(
      transport: transport,
      target: target,
      offeredProtocols: offered,
      origin: origin,
      hasAuthorizationHeader: hasAuthorizationHeader,
    ),
    mount: mount,
    allowedOrigins: origins,
    slots: slots ?? SessionSlots(SessionOptions(maxSessions: 8)),
  );

  test('OT-SES-001 exact mount is accepted', () {
    final wt = accept(
      transport: SessionTransportKind.webTransport,
      target: '/$mount',
      origin: 'https://app.example',
    );
    expect(wt.status, 200);
    expect(wt.protocol, ProtocolTokens.messagePack);

    final ws = accept(
      transport: SessionTransportKind.webSocket,
      target: '/$mount-ws',
      origin: 'https://app.example',
    );
    expect(ws.status, 101);
  });

  test('OT-SES-001 other case and trailing slash are 404', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/Desk/.well-known/desk',
      ).status,
      404,
    );
    expect(
      accept(
        transport: SessionTransportKind.webSocket,
        target: '/$mount-ws/',
      ).status,
      404,
    );
  });

  test('OT-SES-005 OT-SES-010 no protocol is 400', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/$mount',
        offered: const [],
      ).status,
      400,
    );
  });

  test('OT-SES-005 OT-SES-010 unknown protocol is 400', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/$mount',
        offered: const ['opentransport.2.msgpack'],
      ).status,
      400,
    );
  });

  test('OT-SES-010 first supported token wins', () {
    final response = accept(
      transport: SessionTransportKind.webTransport,
      target: '/$mount',
      offered: const [ProtocolTokens.json, ProtocolTokens.messagePack],
    );
    expect(response.protocol, ProtocolTokens.json);
    expect(response.codec, SessionCodecKind.json);
  });

  test('OT-SES-010 answer not offered is refused by the client', () {
    expect(
      SessionConnect.tryAcceptAnswer(msgpack, ProtocolTokens.json).accepted,
      isFalse,
    );
  });

  test('OT-SES-012 unknown Origin is 403', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/$mount',
        origin: 'https://elsewhere.example',
      ).status,
      403,
    );
  });

  test('OT-SES-012 missing Origin is accepted', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/$mount',
      ).accepted,
      isTrue,
    );
  });

  test('OT-SES-013 query string is 400', () {
    final request = SessionConnectRequest(
      transport: SessionTransportKind.webTransport,
      target: '/$mount?access_token=abc',
      offeredProtocols: msgpack,
    );
    expect(request.hasQuery, isTrue);
    expect(
      SessionConnect.accept(
        request: request,
        mount: mount,
        allowedOrigins: origins,
        slots: SessionSlots(SessionOptions(maxSessions: 8)),
      ).status,
      400,
    );
  });

  test('OT-SES-013 Authorization header is 400', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/$mount',
        hasAuthorizationHeader: true,
      ).status,
      400,
    );
  });

  test('connect-while-the-host-drains-is-503: a host that drains takes no more sessions, answers 503, and a refusal holds no slot', () {
    final slots = SessionSlots(SessionOptions(maxSessions: 8));
    final first = accept(
      transport: SessionTransportKind.webTransport,
      target: '/$mount',
      slots: slots,
    );
    expect(first.accepted, isTrue);
    expect(slots.held, 1);
    slots.drain();
    for (final transport in SessionTransportKind.values) {
      final refused = accept(
        transport: transport,
        target: transport == SessionTransportKind.webSocket
            ? '/$mount-ws'
            : '/$mount',
        slots: slots,
      );
      expect(refused.status, 503);
      expect(refused.protocol, isNull);
      expect(refused.slot, isNull);
    }
    expect(slots.held, 1, reason: 'the session of before is the only one');
  });

  test('connect-over-the-session-cap-is-503: with maxSessions 1 and one session held a second CONNECT is 503, and it holds no slot', () {
    final slots = SessionSlots(SessionOptions(maxSessions: 1));
    final held = accept(
      transport: SessionTransportKind.webTransport,
      target: '/$mount',
      slots: slots,
    );
    expect(held.status, 200);
    expect(
      accept(
        transport: SessionTransportKind.webSocket,
        target: '/$mount-ws',
        slots: slots,
      ).status,
      503,
    );
    expect(slots.held, 1);
    // The session ended: its slot is free again, for either transport (the cap counts all transports together).
    held.slot!.release();
    expect(slots.held, 0);
    expect(
      accept(
        transport: SessionTransportKind.webSocket,
        target: '/$mount-ws',
        slots: slots,
      ).status,
      101,
    );
  });

  test('OT-SES-005 a request that another rule refuses holds no slot, even when the host is full', () {
    final slots = SessionSlots(SessionOptions(maxSessions: 1));
    final taken = slots.tryTake();
    expect(taken, isNotNull);
    for (final (target, status) in [
      ('/elsewhere', 404),
      ('/$mount?access_token=abc', 400),
    ]) {
      expect(
        accept(
          transport: SessionTransportKind.webTransport,
          target: target,
          slots: slots,
        ).status,
        status,
        reason: target,
      );
    }
    expect(slots.held, 1);
  });

  test('OT-SES-005 the check against the cap and the taking of the slot are one step: a slot is taken once for each success', () {
    final slots = SessionSlots(SessionOptions(maxSessions: 3));
    final taken = [for (var i = 0; i < 5; i++) slots.tryTake()];
    expect(
      [for (final slot in taken) slot != null],
      [true, true, true, false, false],
    );
    expect(slots.held, 3);
    for (final slot in taken.whereType<SessionSlot>()) {
      slot.release();
    }
    expect(slots.held, 0);
  });

  test('OT-SES-005 a slot is returned once: a second return is refused and does not raise the cap', () {
    final slots = SessionSlots(SessionOptions(maxSessions: 2));
    final a = slots.tryTake()!;
    final b = slots.tryTake()!;
    a.release();
    expect(a.isReleased, isTrue);
    expect(a.release, throwsStateError);
    expect(slots.held, 1, reason: 'the slot of b is still held');
    expect(slots.tryTake(), isNotNull);
    expect(slots.tryTake(), isNull, reason: 'the cap of 2 holds');
    expect(b.isReleased, isFalse);
  });

  test(
    'the cap of the slots is the one of the options: there is no second number',
    () {
      expect(SessionSlots(SessionOptions(maxSessions: 17)).maxSessions, 17);
    },
  );

  test('max-sessions-below-one-refused: a cap below one is refused when the slots or the options are built', () {
    for (final bad in [0, -1]) {
      expect(
        () => SessionSlots(SessionOptions(maxSessions: bad)),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'maxSessions'),
        ),
      );
      expect(
        SessionOptions(maxSessions: bad).validate,
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'maxSessions'),
        ),
      );
    }
    expect(SessionSlots(SessionOptions(maxSessions: 1)).maxSessions, 1);
    expect(SessionOptions(maxSessions: 1).validate, returnsNormally);
  });

  test('OT-SES-001 path is judged before the query', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/other?access_token=abc',
      ).status,
      404,
    );
  });
}
