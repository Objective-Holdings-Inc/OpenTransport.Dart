// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The client side of the anonymous-operation marker (OT-SES-226, OT-SES-316, `catalog.md` OT-CAT-120) through the
// generated client of the spec's own scenario catalog: a session opened with no token sends `AUTHENTICATE` with a null
// token and no other credential, calls the operation the catalog marks anonymous (`v1/public/welcome`), and gets the
// server's 401 `unauthenticated` for an operation it does not mark, which leaves the session open. The peer is scripted
// (the Dart session server serves an operation to a principal only), so the test judges what the client sends and how it
// reads the answers. The scenarios that judge a server (`anonymous-operation`, `anonymous-session`, `rest-anonymous-*`)
// are not run here; `conformance_test.dart` of `open_transport` classifies them.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../../open_transport/test/session/support/desk_catalog.dart';
import 'fixtures/out/session_scenarios/session_scenarios.dart';

final UuidValue _itemId = UuidValue.fromString(
  '0b9e3f2a-4c1d-4e8f-9a7b-1c2d3e4f5a6b',
);

void main() {
  for (final transport in SessionTransportKind.values) {
    for (final codec in SessionCodecKind.values) {
      group(
        'anonymous session through the generated client on ${transport.name} and ${codec.name}',
        () {
          late _ScriptedServer peer;
          late SessionClient session;

          setUp(() async {
            final pair = MemoryDuplexPair(transport: transport, codec: codec);
            peer = _ScriptedServer(pair.server);
            unawaited(peer.run());
            session = SessionClient(
              transport: pair.client,
              options: SessionClientOptions(catalogVersion: '2.1'),
              tokens: null,
            );
            addTearDown(session.dispose);
            await session.handshake();
          });

          test('AUTHENTICATE carries a null token and nothing else', () {
            expect(peer.authenticates, hasLength(1));
            expect(peer.authenticates.single, isNull);
            expect(session.closeCode, isNull);
          });

          test('Welcome, the operation the catalog marks anonymous, is called and answered', () async {
            expect(await PublicHubClient(session).welcome(), 'welcome');
            expect(peer.opened, ['v1/public/welcome']);
          });

          test('an operation it does not mark is the server\'s 401 unauthenticated, and the session stays open', () async {
            await expectLater(
              ItemsHubClient(session).get(_itemId),
              throwsA(
                isA<SessionScenariosProblem>()
                    .having((e) => e.problem.status, 'status', 401)
                    .having((e) => e.problem.title, 'title', 'unauthenticated'),
              ),
            );
            expect(session.closeCode, isNull);
            expect(await PublicHubClient(session).welcome(), 'welcome');
            expect(peer.opened, ['v1/items/get/{id}', 'v1/public/welcome']);
          });
        },
      );
    }
  }
}

/// A server that answers an anonymous session as OT-SES-226 and OT-SES-316 say: `v1/public/welcome` is served, every
/// other operation is a 401 `unauthenticated` on its stream.
final class _ScriptedServer {
  _ScriptedServer(this._session);

  final DuplexSession _session;
  final OperationCatalog _catalog = DeskCatalog();

  /// The token of each `AUTHENTICATE` read, null for an anonymous session.
  final List<String?> authenticates = [];

  /// The operation of each `OPEN` read, in order.
  final List<String> opened = [];

  Future<void> run() async {
    final codec = _session.codec;
    final hello = await _read(_session.control);
    expect(hello.type, FrameType.hello);
    final authenticate = await _read(_session.control);
    expect(authenticate.type, FrameType.authenticate);
    final token = ProtocolCodec.readAuthenticate(codec, authenticate.payload);
    expect(token.reason, WireReason.none);
    authenticates.add(token.value!.token);
    await _session.control.write(
      FrameBytes.encodePayload(
        FrameType.hello,
        codec,
        (take) => ProtocolCodec.writeHello(codec, const Hello('2.1'), take),
      ),
    );
    await _session.control.write(
      FrameBytes.encodePayload(
        FrameType.authenticated,
        codec,
        (take) => ProtocolCodec.writeAuthenticated(
          codec,
          const Authenticated(3600000000),
          take,
        ),
      ),
    );
    await for (final stream in _session.acceptStreams()) {
      await _serve(stream);
    }
  }

  Future<void> _serve(DuplexStream stream) async {
    final codec = _session.codec;
    final frame = await _read(stream);
    expect(frame.type, FrameType.open);
    final open = ProtocolCodec.readOpen(codec, frame.payload, _catalog);
    final operation = open.value!.operation;
    opened.add(operation);
    expect((await _read(stream)).type, FrameType.end);
    if (operation == 'v1/public/welcome') {
      await stream.write(
        FrameBytes.encode(SessionFrame(FrameType.message, _welcome(codec))),
      );
      await stream.write(FrameBytes.encode(SessionFrame.end));
    } else {
      await stream.write(
        FrameBytes.encodePayload(
          FrameType.problem,
          codec,
          (take) => ProtocolCodec.writeProblem(
            codec,
            ProblemCodes.unauthenticated,
            take,
          ),
        ),
      );
    }
    await stream.finish();
  }

  Future<SessionFrame> _read(DuplexStream stream) async {
    final raw = await stream.read();
    final decoded = FrameCodec.tryRead(
      raw!,
      _session.transport,
      SessionLimits.messagePayload,
    );
    expect(decoded.reason, FrameReason.none);
    return decoded.frame!;
  }

  static Uint8List _welcome(SessionCodecKind codec) {
    switch (codec) {
      case SessionCodecKind.json:
        final writer = JsonWriter();
        expect(writer.writeString('welcome'), WireReason.none);
        return writer.toBytes();
      case SessionCodecKind.messagePack:
        final writer = MessagePackWriter();
        expect(writer.writeString('welcome'), WireReason.none);
        return writer.toBytes();
    }
  }
}
