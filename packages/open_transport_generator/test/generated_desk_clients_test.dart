// End-to-end typed clients over the session layer's in-memory harness: unary, server-stream,
// record change and edit, a client-channel push, and a problem.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../../open_transport/test/session/support/harness.dart';
import 'fixtures/out/desk/desk.dart';

final UuidValue missingId = UuidValue.fromString(
  'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
);

void main() {
  test('unary Get returns a typed Item', () async {
    final items = await _start();
    final item = await items.get(itemId);
    expect(item.id, itemId);
    expect(item.text, 'first');
  });

  test('server-stream Watch yields typed Ticks', () async {
    final items = await _start();
    final ticks = await items.watch(itemId, const Empty()).toList();
    expect(ticks, [const Tick(count: 7)]);
  });

  test('record Open then edit yields the snapshot on changes', () async {
    final boards = await _startBoards();
    final handle = await boards.open(id: itemId);
    addTearDown(handle.dispose);
    expect(handle.snapshot.text, 'board');
    final next = handle.changes.first;
    await handle.edit(const ItemPatch(text: 'edited'));
    expect((await next).text, 'edited');
  });

  test('record Open then a server change yields on changes', () async {
    final boards = await _startBoards(emitChange: true);
    final handle = await boards.open(id: itemId);
    addTearDown(handle.dispose);
    expect(handle.snapshot.text, 'board');
    final changed = await handle.changes.first;
    expect(changed.text, 'changed');
  });

  test('client-channel Notify is a typed push', () async {
    final items = await _start();
    final channel = await items.openClientChannel();
    final pushes = await channel.pushes.toList();
    expect(pushes, hasLength(1));
    expect(pushes.single, isA<ItemsHubNotify>());
    expect((pushes.single as ItemsHubNotify).value, const Tick(count: 3));
  });

  test('a missing Get throws DeskProblem', () async {
    final items = await _start();
    try {
      await items.get(missingId);
      fail('the call succeeded');
    } on DeskProblem catch (e) {
      expect(e.problem.status, 404);
      expect(e.problem.title, 'not-found');
    }
  });

  test(
    'a missing end on Watch is missing-end, not a successful stream',
    () async {
      final items = await _start(fault: 'missing-end');
      expect(
        () => items.watch(itemId, const Empty()).toList(),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'missing-end'),
        ),
      );
    },
  );

  test('an extra unary MESSAGE resets frame-error', () async {
    final items = await _start(fault: 'extra-message');
    expect(
      () => items.get(itemId),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'expected end, got message',
        ),
      ),
    );
  });

  test('a PROBLEM status outside OT-SES-401 is range', () async {
    final items = await _start(fault: 'bad-status');
    expect(
      () => items.get(itemId),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'range')),
    );
  });

  test('cancelling Watch resets cancel', () async {
    final handler = _DeskOpsHandler(fault: 'cancel');
    final session = await _sessionWith(handler);
    final items = ItemsHubClient(session);
    final received = Completer<void>();
    final sub = items.watch(itemId, const Empty()).listen((_) {
      if (!received.isCompleted) {
        received.complete();
      }
    });
    addTearDown(sub.cancel);
    await received.future;
    await sub.cancel();
    expect(await handler.resetSeen.future, StreamResetCode.cancel);
  });
}

Future<ItemsHubClient> _start({String? fault}) async {
  final session = await _session(fault: fault);
  return ItemsHubClient(session);
}

Future<BoardsHubClient> _startBoards({bool emitChange = false}) async {
  final session = await _session(emitChange: emitChange);
  return BoardsHubClient(session);
}

Future<SessionClient> _session({bool emitChange = false, String? fault}) =>
    _sessionWith(_DeskOpsHandler(emitChange: emitChange, fault: fault));

Future<SessionClient> _sessionWith(_DeskOpsHandler handler) async {
  final harness = SessionHarness.startReady(
    catalog: _DeskOpsCatalog(),
    handler: handler,
  );
  addTearDown(harness.dispose);
  final session = SessionClient(
    transport: harness.duplex.client,
    options: SessionClientOptions(
      catalogVersion: '1.0',
      clock: harness.time,
      enableAutoRefresh: false,
    ),
    tokens: (_) async => 'member',
  );
  addTearDown(session.dispose);
  await session.handshake();
  return session;
}

final class _DeskOpsCatalog implements OperationCatalog {
  _DeskOpsCatalog()
    : _operations = {
        'v1/items/get/{id}': _op('v1/items/get/{id}', CallShape.unary, [
          const ParameterSlot('id', SlotKind.uuid),
        ]),
        'v1/items': _op('v1/items', CallShape.unary, const []),
        'v1/items/watch/{id}': _op(
          'v1/items/watch/{id}',
          CallShape.serverStream,
          [const ParameterSlot('id', SlotKind.uuid)],
        ),
        'v1/items/upload': _op(
          'v1/items/upload',
          CallShape.clientStream,
          const [],
        ),
        'v1/items/chat/{id}': _op('v1/items/chat/{id}', CallShape.duplex, [
          const ParameterSlot('id', SlotKind.uuid),
        ]),
        'v1/items/notify': _op('v1/items/notify', CallShape.push, const []),
        'v1/items/client': _op(
          'v1/items/client',
          CallShape.clientChannel,
          const [],
        ),
        'v1/boards/open/{id}': _op('v1/boards/open/{id}', CallShape.duplex, [
          const ParameterSlot('id', SlotKind.nullableUuid),
        ]),
        'v1/echo': _op('v1/echo', CallShape.unary, const []),
      };

  final Map<String, OperationDescriptor> _operations;

  @override
  String get version => '1.0';

  @override
  OperationDescriptor? tryGet(String key) => _operations[key];

  static OperationDescriptor _op(
    String key,
    CallShape shape,
    List<ParameterSlot> parameters,
  ) => OperationDescriptor(
    key: key,
    shape: shape,
    parameters: parameters,
    roles: const ['member'],
  );
}

final class _DeskOpsHandler implements OperationHandler {
  _DeskOpsHandler({this.emitChange = false, this.fault});

  final bool emitChange;
  final String? fault;
  final Completer<StreamResetCode?> resetSeen = Completer<StreamResetCode?>();

  @override
  Future<void> handle(OperationCall operation) async {
    switch (operation.operation.key) {
      case 'v1/items/get/{id}':
        final id = (operation.open.parameters[0].value as UuidSlotValue).value;
        if (id == missingId) {
          await operation.writeProblem(
            const Problem(
              status: 404,
              title: 'not-found',
              type: 'https://opentransport.dev/problems/not-found',
            ),
          );
          return;
        }
        await operation.writeMessage(
          _encode(
            operation.codec,
            Item(id: id, text: 'first'),
            ItemCodec.writeJson,
            ItemCodec.writeMessagePack,
          ),
        );
        if (fault == 'extra-message') {
          await operation.writeMessage(
            _encode(
              operation.codec,
              Item(id: id, text: 'first'),
              ItemCodec.writeJson,
              ItemCodec.writeMessagePack,
            ),
          );
        }
        if (fault == 'bad-status') {
          await operation.writeProblem(
            const Problem(
              status: 418,
              title: 'teapot',
              type: 'https://example.test/teapot',
            ),
          );
          return;
        }
        await operation.writeEnd();
      case 'v1/items/watch/{id}':
        await operation.writeMessage(
          _encode(
            operation.codec,
            const Tick(count: 7),
            TickCodec.writeJson,
            TickCodec.writeMessagePack,
          ),
        );
        if (fault == 'missing-end') {
          await operation.stream.finish();
          return;
        }
        if (fault == 'cancel') {
          while (true) {
            final bytes = await operation.stream.read();
            if (bytes == null) {
              if (!resetSeen.isCompleted) {
                resetSeen.complete(operation.stream.peerReset);
              }
              return;
            }
          }
        }
        await operation.writeEnd();
      case 'v1/items/client':
        await operation.writePush(
          'v1/items/notify',
          _encode(
            operation.codec,
            const Tick(count: 3),
            TickCodec.writeJson,
            TickCodec.writeMessagePack,
          ),
        );
        await operation.writeEnd();
      case 'v1/boards/open/{id}':
        final id = switch (operation.open.parameters[0].value) {
          UuidSlotValue(:final value) => value,
          _ => itemId,
        };
        var text = 'board';
        await operation.writeMessage(
          _encode(
            operation.codec,
            Item(id: id, text: text),
            ItemCodec.writeJson,
            ItemCodec.writeMessagePack,
          ),
        );
        if (emitChange) {
          await operation.writeMessage(
            _encode(
              operation.codec,
              Item(id: id, text: 'changed'),
              ItemCodec.writeJson,
              ItemCodec.writeMessagePack,
            ),
          );
          await operation.writeEnd();
          return;
        }
        while (true) {
          final read = await SessionFrames.read(
            operation.stream,
            operation.transport,
          );
          final frame = read.frame;
          if (frame == null || frame.type == FrameType.end) {
            await operation.writeEnd();
            return;
          }
          if (frame.type != FrameType.message) {
            continue;
          }
          final patch = _decode<ItemPatch>(
            operation.codec,
            frame.payload,
            ItemPatchCodec.readJson,
            ItemPatchCodec.readMessagePack,
          );
          text = patch.text ?? text;
          await operation.writeMessage(
            _encode(
              operation.codec,
              Item(id: id, text: text),
              ItemCodec.writeJson,
              ItemCodec.writeMessagePack,
            ),
          );
        }
      default:
        await operation.writeEnd();
    }
  }
}

Uint8List _encode<T>(
  SessionCodecKind codec,
  T value,
  WireReason Function(JsonWriter, T) json,
  WireReason Function(MessagePackWriter, T) messagePack,
) {
  switch (codec) {
    case SessionCodecKind.json:
      final w = JsonWriter();
      expect(json(w, value), WireReason.none);
      return w.toBytes();
    case SessionCodecKind.messagePack:
      final w = MessagePackWriter();
      expect(messagePack(w, value), WireReason.none);
      return w.toBytes();
  }
}

T _decode<T extends Object>(
  SessionCodecKind codec,
  Uint8List bytes,
  T? Function(JsonReader) json,
  T? Function(MessagePackReader) messagePack,
) {
  switch (codec) {
    case SessionCodecKind.json:
      final value = json(JsonReader(bytes));
      if (value == null) {
        throw StateError('json did not decode');
      }
      return value;
    case SessionCodecKind.messagePack:
      final value = messagePack(MessagePackReader(bytes));
      if (value == null) {
        throw StateError('messagepack did not decode');
      }
      return value;
  }
}
