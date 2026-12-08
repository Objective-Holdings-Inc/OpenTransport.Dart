// The generated client of `duplex-hub.catalog.json`, the hub a first consumer builds its Dart client from, over the
// session layer's in-memory harness against a stub server of that hub: one duplex call `Stream` whose request and
// response are the six-case union `AccountStreamMessage`, in both session codecs.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../../open_transport/test/session/support/harness.dart';
import 'fixtures/out/duplex_hub/duplex_hub.dart';

final UuidValue firstId = UuidValue.fromString(
  '11111111-2222-3333-4444-555555555555',
);
final UuidValue secondId = UuidValue.fromString(
  'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
);

/// One value of every case of the union (the case `AccountRefused` twice: with and without its nullable `uuid`),
/// with `int64` members beyond 2^53 and the extremes of the range, and a member of each enum.
final List<AccountStreamMessage> everyCase = [
  const AccountOpen(),
  const AccountConnect(kind: ConnectorKind.calendar, label: 'work'),
  AccountRemove(accountId: firstId),
  AccountSnapshot(
    accounts: [
      AccountSummary(
        ageMicroseconds: 9007199254740993,
        id: firstId,
        kind: ConnectorKind.mail,
        label: 'mail',
        state: AccountState.connected,
      ),
      AccountSummary(
        ageMicroseconds: -9223372036854775808,
        id: secondId,
        kind: ConnectorKind.storage,
        label: '',
        state: AccountState.failed,
      ),
      AccountSummary(
        ageMicroseconds: 9223372036854775807,
        id: firstId,
        kind: ConnectorKind.calendar,
        label: 'café',
        state: AccountState.pending,
      ),
    ],
  ),
  AccountAuthorize(
    accountId: secondId,
    authorizeUrl: UriValue.parse('https://idp.example/a'),
  ),
  const AccountRefused(accountId: null, reason: 'no such kind'),
  AccountRefused(accountId: firstId, reason: 'already connected'),
];

/// The name of the case of [message]: an exhaustive `switch` over the sealed union.
String caseOf(AccountStreamMessage message) => switch (message) {
  AccountAuthorize() => 'authorize',
  AccountConnect() => 'connect',
  AccountOpen() => 'open',
  AccountRefused() => 'refused',
  AccountRemove() => 'remove',
  AccountSnapshot() => 'snapshot',
};

void main() {
  for (final codec in SessionCodecKind.values) {
    group('over ${codec.name}', () {
      test('every case of the union goes out and comes back; close ends both directions', () async {
        final server = _StubServer();
        final hub = await _connect(server, codec: codec, token: 'user');
        final call = await hub.stream();
        for (final message in everyCase) {
          await call.send(message);
        }
        await call.close();
        final replies = await call.replies.toList();
        expect(replies, everyCase);
        expect(server.received, everyCase);
        expect(replies.map(caseOf).toSet(), {
          'authorize',
          'connect',
          'open',
          'refused',
          'remove',
          'snapshot',
        });
        expect(server.clientEnded.isCompleted, isTrue);
      });

      test('the server ending the stream completes the replies', () async {
        final server = _StubServer(endAfterFirst: true);
        final hub = await _connect(server, codec: codec, token: 'user');
        final call = await hub.stream();
        await call.send(const AccountOpen());
        expect(await call.replies.toList(), [const AccountOpen()]);
        expect(server.received, [const AccountOpen()]);
      });
    });
  }

  test('a caller without the role User is refused with 403 and the handler never runs', () async {
    final server = _StubServer();
    final hub = await _connect(
      server,
      codec: SessionCodecKind.messagePack,
      token: 'member',
    );
    final call = await hub.stream();
    await expectLater(
      call.replies,
      emitsInOrder([
        emitsError(
          isA<DuplexHubProblem>()
              .having((e) => e.problem.status, 'status', 403)
              .having((e) => e.problem.title, 'title', 'forbidden'),
        ),
        emitsDone,
      ]),
    );
    expect(server.entered, isFalse);
  });

  test('a 401 the server writes is a DuplexHubProblem of status 401', () async {
    // The session layer writes 401 for an anonymous session, which a SessionClient cannot open (its token source
    // always returns a token), so the stub server writes the problem the hub declares.
    final server = _StubServer(unauthenticated: true);
    final hub = await _connect(
      server,
      codec: SessionCodecKind.json,
      token: 'user',
    );
    final call = await hub.stream();
    await expectLater(
      call.replies,
      emitsInOrder([
        emitsError(
          isA<DuplexHubProblem>()
              .having((e) => e.problem.status, 'status', 401)
              .having((e) => e.problem.title, 'title', 'unauthenticated'),
        ),
        emitsDone,
      ]),
    );
    expect(server.entered, isTrue);
  });
}

Future<ConnectorsHubClient> _connect(
  _StubServer server, {
  required SessionCodecKind codec,
  required String token,
}) async {
  final harness = SessionHarness.startReady(
    codec: codec,
    catalog: _HubCatalog(),
    handler: server,
    validator: _TokenValidator(),
  );
  addTearDown(() => expect(server.faults, isEmpty));
  addTearDown(harness.dispose);
  final session = SessionClient(
    transport: harness.duplex.client,
    options: SessionClientOptions(
      catalogVersion: '1.0',
      clock: harness.time,
      enableAutoRefresh: false,
    ),
    tokens: (_) async => token,
  );
  addTearDown(session.dispose);
  await session.handshake();
  return ConnectorsHubClient(session);
}

/// `v1/connectors/stream` of the fixture: the composed path of the catalog, a duplex call, role `User`.
final class _HubCatalog implements OperationCatalog {
  final OperationDescriptor _stream = OperationDescriptor(
    key: 'v1/connectors/stream',
    shape: CallShape.duplex,
    parameters: const [],
    roles: const ['User'],
  );

  @override
  String get version => '1.0';

  @override
  OperationDescriptor? tryGet(String key) =>
      key == _stream.key ? _stream : null;
}

/// Two bearer tokens: `user` holds the role `User`, `member` does not.
final class _TokenValidator implements CredentialValidator {
  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    final roles = switch (token) {
      'user' => const ['User'],
      'member' => const ['member'],
      _ => null,
    };
    if (roles == null) {
      return CredentialValidation.refused;
    }
    return CredentialValidation.accept(
      SessionPrincipal(
        subject: 's1',
        issuer: 'https://issuer.example',
        roles: roles,
        issuedAt: now,
      ),
      expiry: now.add(const Duration(seconds: 300)),
    );
  }
}

/// The stub server of the hub: decodes every request with the generated codec, records it, and answers with the same
/// value encoded again, so the client reads back what the server understood. `END` of the client is answered with `END`.
final class _StubServer implements OperationHandler {
  _StubServer({this.endAfterFirst = false, this.unauthenticated = false});

  /// Ends the stream after answering the first request.
  final bool endAfterFirst;

  /// Answers the call with a 401 problem instead of reading it.
  final bool unauthenticated;

  /// Whether the session layer handed a call to this handler (a refused call never does).
  bool entered = false;

  /// The requests the server decoded, in order.
  final List<AccountStreamMessage> received = [];

  /// What went wrong inside the handler. The test body asserts it is empty: an `expect` in the handler
  /// would fail inside the session layer, not in the test (issue 60).
  final List<String> faults = [];

  /// Completes when the server read the client's `END`.
  final Completer<void> clientEnded = Completer<void>();

  @override
  Future<void> handle(OperationCall operation) async {
    entered = true;
    if (unauthenticated) {
      await operation.writeProblem(
        const Problem(
          status: 401,
          title: 'unauthenticated',
          type: 'https://opentransport.dev/problems/unauthenticated',
        ),
      );
      return;
    }
    while (true) {
      final read = await SessionFrames.read(
        operation.stream,
        operation.transport,
      );
      final frame = read.frame;
      if (frame == null) {
        return;
      }
      if (frame.type == FrameType.end) {
        clientEnded.complete();
        await operation.writeEnd();
        return;
      }
      if (frame.type != FrameType.message) {
        faults.add('a ${frame.type.name} where a MESSAGE was expected');
        return;
      }
      final message = _decode(operation.codec, frame.payload);
      if (message == null) {
        faults.add('a request that did not decode');
        return;
      }
      received.add(message);
      final reply = _encode(operation.codec, message);
      if (reply == null) {
        faults.add('a reply that did not encode');
        return;
      }
      await operation.writeMessage(reply);
      if (endAfterFirst) {
        await operation.writeEnd();
        return;
      }
    }
  }
}

/// The bytes of [value], or null when the codec refused it.
Uint8List? _encode(SessionCodecKind codec, AccountStreamMessage value) {
  switch (codec) {
    case SessionCodecKind.json:
      final w = JsonWriter();
      return AccountStreamMessageCodec.writeJson(w, value) == WireReason.none
          ? w.toBytes()
          : null;
    case SessionCodecKind.messagePack:
      final w = MessagePackWriter();
      return AccountStreamMessageCodec.writeMessagePack(w, value) ==
              WireReason.none
          ? w.toBytes()
          : null;
  }
}

/// The request in [bytes], or null when the codec refused them.
AccountStreamMessage? _decode(SessionCodecKind codec, Uint8List bytes) =>
    switch (codec) {
      SessionCodecKind.json => AccountStreamMessageCodec.readJson(
        JsonReader(bytes),
      ),
      SessionCodecKind.messagePack => AccountStreamMessageCodec.readMessagePack(
        MessagePackReader(bytes),
      ),
    };
