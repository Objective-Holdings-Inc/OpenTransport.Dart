// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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
    bool takingSessions = true,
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
    takingSessions: takingSessions,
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

  test('OT-SES-005 not taking sessions is 503', () {
    expect(
      accept(
        transport: SessionTransportKind.webTransport,
        target: '/$mount',
        takingSessions: false,
      ).status,
      503,
    );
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
