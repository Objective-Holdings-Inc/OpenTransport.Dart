// The generated client and codecs of `existing_types.catalog.json`, written against the hand-written classes of the
// package `existing_contracts` (the mode `types_library`, issue 56): a duplex call of a six-case union over the session
// layer's in-memory harness in both session codecs, and the strict readers of the generated codecs on the other wire
// forms. The DTOs here are not generated and carry no mapper: the codecs build them with their own constructors.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:existing_contracts/existing_contracts.dart';
import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../../open_transport/test/session/support/harness.dart';
import 'fixtures/out/existing_types/existing_types.dart';

final UuidValue firstId = UuidValue.fromString(
  '11111111-2222-3333-4444-555555555555',
);
final UuidValue secondId = UuidValue.fromString(
  'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
);

/// One value of every case of the union (`AccountRefused` with and without its nullable `uuid`), `int64` members beyond
/// 2^53 and at both ends of the range, and a member of each enum.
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
    authorizeUrl: UriValue.parse('https://idp.example/a?x=1#f'),
  ),
  const AccountRefused(accountId: null, reason: 'no such kind'),
  AccountRefused(accountId: firstId, reason: 'already connected'),
];

/// The name of the case of [message]: an exhaustive `switch` over the sealed union of the hand-written package.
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
      test('every case of the union goes out and comes back through the hand-written classes; close ends both directions', () async {
        final server = _StubServer();
        final hub = await _connect(server, codec: codec);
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

      test('the unary call with an enum path parameter reads a hand-written AccountSummary', () async {
        final server = _StubServer();
        final hub = await _connect(server, codec: codec);
        final summary = await hub.latest(ConnectorKind.storage);
        expect(summary, _latest);
        expect(summary, isA<AccountSummary>());
        expect(server.paths, ['v1/connectors/latest/{kind}']);
      });
    });
  }

  group('the strict readers refuse every other wire form of a hand-written class', () {
    const id = '"id":"11111111-2222-3333-4444-555555555555"';

    AccountSummary? readJson(String text, {WireReason? reason}) {
      final reader = JsonReader(Uint8List.fromList(utf8.encode(text)));
      final value = AccountSummaryCodec.readJson(reader);
      if (reason != null) {
        expect(reader.reason, reason, reason: text);
      }
      return value;
    }

    test('the form the writer writes is read, with int64 exact beyond 2^53', () {
      final value = readJson(
        '{"ageMicroseconds":9007199254740993,$id,"kind":1,"label":"x","state":2}',
        reason: WireReason.none,
      );
      expect(
        value,
        AccountSummary(
          ageMicroseconds: 9007199254740993,
          id: firstId,
          kind: ConnectorKind.calendar,
          label: 'x',
          state: AccountState.expired,
        ),
      );
    });

    test('a map keyed by uuid is written in key order and read back into the hand-written class', () {
      final index = AccountIndex(byId: {secondId: _latest, firstId: _latest});
      final w = JsonWriter();
      expect(AccountIndexCodec.writeJson(w, index), WireReason.none);
      final text = utf8.decode(w.toBytes());
      expect(
        text.indexOf(firstId.toString()),
        lessThan(text.indexOf(secondId.toString())),
        reason: text,
      );
      expect(AccountIndexCodec.readJson(JsonReader(w.toBytes())), index);
      final pack = MessagePackWriter();
      expect(AccountIndexCodec.writeMessagePack(pack, index), WireReason.none);
      expect(
        AccountIndexCodec.readMessagePack(MessagePackReader(pack.toBytes())),
        index,
      );
    });

    test('a stringified number, a fraction and an exponent are refused', () {
      for (final age in ['"1"', '1.0', '1e0', '1.5']) {
        expect(
          readJson(
            '{"ageMicroseconds":$age,$id,"kind":1,"label":"x","state":2}',
          ),
          isNull,
          reason: age,
        );
      }
    });

    test('an enum by name, an undeclared enum value, a member out of order, a missing and an extra member are refused', () {
      const cases = {
        '{"ageMicroseconds":1,$id,"kind":"calendar","label":"x","state":2}':
            WireReason.wrongType,
        '{"ageMicroseconds":1,$id,"kind":9,"label":"x","state":2}':
            WireReason.undeclaredEnum,
        '{$id,"ageMicroseconds":1,"kind":1,"label":"x","state":2}':
            WireReason.memberOrder,
        '{"ageMicroseconds":1,$id,"kind":1,"label":"x"}':
            WireReason.missingMember,
        '{"ageMicroseconds":1,$id,"kind":1,"label":"x","state":2,"more":0}':
            WireReason.unknownMember,
        '{"ageMicroseconds":1,"id":"11111111222233334444555555555555","kind":1,"label":"x","state":2}':
            WireReason.nonCanonicalText,
      };
      for (final MapEntry(key: text, value: reason) in cases.entries) {
        expect(readJson(text, reason: reason), isNull, reason: text);
      }
    });

    test('a MessagePack array of another length, and a map instead of the array, are refused', () {
      final w = MessagePackWriter()
        ..writeArrayHeader(4)
        ..writeInt64(1);
      expect(w.writeUuid(firstId), WireReason.none);
      w
        ..writeInt32(1)
        ..writeString('x')
        ..endContainer();
      final reader = MessagePackReader(w.toBytes());
      expect(AccountSummaryCodec.readMessagePack(reader), isNull);
      expect(reader.reason, isNot(WireReason.none));
      final map = MessagePackReader(Uint8List.fromList([0x80]));
      expect(AccountSummaryCodec.readMessagePack(map), isNull);
      expect(map.reason, isNot(WireReason.none));
    });

    test('a reply that is not the wire form of the type is an error of the client, not a value', () async {
      final server = _StubServer(garbledReply: true);
      final hub = await _connect(server, codec: SessionCodecKind.json);
      final summary = hub.latest(ConnectorKind.mail);
      await expectLater(
        summary,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('AccountSummary did not decode'),
          ),
        ),
      );
    });
  });
}

final AccountSummary _latest = AccountSummary(
  ageMicroseconds: 42,
  id: UuidValue.fromString('11111111-2222-3333-4444-555555555555'),
  kind: ConnectorKind.storage,
  label: 'latest',
  state: AccountState.connected,
);

Future<ConnectorsHubClient> _connect(
  _StubServer server, {
  required SessionCodecKind codec,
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
    tokens: (_) async => 'user',
  );
  addTearDown(session.dispose);
  await session.handshake();
  return ConnectorsHubClient(session);
}

/// The two operations of the fixture hub, by the composed path of the catalog.
final class _HubCatalog implements OperationCatalog {
  final OperationDescriptor _stream = OperationDescriptor(
    key: 'v1/connectors/stream',
    shape: CallShape.duplex,
    parameters: const [],
    roles: const ['User'],
  );
  final OperationDescriptor _latest = OperationDescriptor(
    key: 'v1/connectors/latest/{kind}',
    shape: CallShape.unary,
    parameters: const [ParameterSlot('kind', SlotKind.int32)],
    roles: const ['User'],
  );

  @override
  String get version => '1.0';

  @override
  OperationDescriptor? tryGet(String key) => switch (key) {
    'v1/connectors/stream' => _stream,
    'v1/connectors/latest/{kind}' => _latest,
    _ => null,
  };
}

/// One bearer token, `user`, that holds the role `User`.
final class _TokenValidator implements CredentialValidator {
  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async =>
      token == 'user'
      ? CredentialValidation.accept(
          SessionPrincipal(
            subject: 's1',
            issuer: 'https://issuer.example',
            roles: const ['User'],
            issuedAt: now,
          ),
          expiry: now.add(const Duration(seconds: 300)),
        )
      : CredentialValidation.refused;
}

/// The stub server of the hub: decodes each request of the duplex call with the generated codec, records it and answers
/// with the same value encoded again; answers the unary call with a fixed hand-written summary.
final class _StubServer implements OperationHandler {
  _StubServer({this.garbledReply = false});

  /// Answers the unary call with a payload that is not the wire form of a summary.
  final bool garbledReply;

  /// The requests the server decoded, in order.
  final List<AccountStreamMessage> received = [];

  /// The keys of the operations the server was called for.
  final List<String> paths = [];

  /// What went wrong inside the handler; the test body asserts it is empty.
  final List<String> faults = [];

  /// Completes when the server read the `END` of the client.
  final Completer<void> clientEnded = Completer<void>();

  @override
  Future<void> handle(OperationCall operation) async {
    paths.add(operation.operation.key);
    if (operation.operation.key.endsWith('/latest/{kind}')) {
      await _answerLatest(operation);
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
    }
  }

  Future<void> _answerLatest(OperationCall operation) async {
    final read = await SessionFrames.read(
      operation.stream,
      operation.transport,
    );
    if (read.frame?.type != FrameType.end) {
      faults.add('the request of a unary call did not end');
      return;
    }
    if (garbledReply) {
      await operation.writeMessage(
        Uint8List.fromList(utf8.encode('{"ageMicroseconds":"42"}')),
      );
    } else {
      final Uint8List bytes;
      final WireReason reason;
      switch (operation.codec) {
        case SessionCodecKind.json:
          final w = JsonWriter();
          reason = AccountSummaryCodec.writeJson(w, _latest);
          bytes = w.toBytes();
        case SessionCodecKind.messagePack:
          final w = MessagePackWriter();
          reason = AccountSummaryCodec.writeMessagePack(w, _latest);
          bytes = w.toBytes();
      }
      if (reason != WireReason.none) {
        faults.add('the summary did not encode: ${reason.code}');
        return;
      }
      await operation.writeMessage(bytes);
    }
    await operation.writeEnd();
  }
}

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

AccountStreamMessage? _decode(SessionCodecKind codec, Uint8List bytes) =>
    switch (codec) {
      SessionCodecKind.json => AccountStreamMessageCodec.readJson(
        JsonReader(bytes),
      ),
      SessionCodecKind.messagePack => AccountStreamMessageCodec.readMessagePack(
        MessagePackReader(bytes),
      ),
    };
