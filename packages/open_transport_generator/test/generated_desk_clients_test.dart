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

import '../../open_transport/test/session/support/forwarding_session.dart';
import '../../open_transport/test/session/support/harness.dart';
import '../../open_transport/test/session/support/recording_session.dart';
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

  test(
    'client-stream Upload sends every frame and reads the typed reply',
    () async {
      final items = await _start();
      final sum = await items.upload(
        Stream.fromIterable(const [Tick(count: 2), Tick(count: 5)]),
      );
      expect(sum, const Tick(count: 7));
    },
  );

  test('duplex Chat sends, reads the replies, and ends on close', () async {
    final items = await _start();
    final chat = await items.chat(itemId);
    final replies = chat.replies.toList();
    await chat.send(Item(id: itemId, text: 'a'));
    await chat.send(Item(id: itemId, text: 'b'));
    await chat.close();
    expect((await replies).map((i) => i.text), ['a!', 'b!']);
  });

  test(
    'every generated call finishes its direction right after END (OT-SES-330)',
    () async {
      late RecordingSession recording;
      final session = await _sessionWith(
        _DeskOpsHandler(),
        wrap: (client) => recording = RecordingSession(client),
      );
      final items = ItemsHubClient(session);
      await items.get(itemId);
      await items.watch(itemId, const Empty()).toList();
      await items.upload(Stream.fromIterable(const [Tick(count: 1)]));
      final chat = await items.chat(itemId);
      final replies = chat.replies.toList();
      await chat.send(Item(id: itemId, text: 'a'));
      await chat.close();
      await replies;
      await (await items.openClientChannel()).pushes.toList();
      expect(recording.streams, const [
        ['open', 'end', 'finish'],
        ['open', 'message', 'end', 'finish'],
        ['open', 'message', 'end', 'finish'],
        ['open', 'message', 'end', 'finish'],
        ['open', 'end', 'finish'],
      ]);
    },
  );

  test(
    'a peer reset of Get surfaces its code through the generated client',
    () async {
      final items = await _start(fault: 'reset');
      await expectLater(
        items.get(itemId),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'refused'),
        ),
      );
    },
  );

  test(
    'a refused frame on Get resets frame-error through the generated client',
    () async {
      final handler = _DeskOpsHandler(fault: 'garbage');
      final items = ItemsHubClient(await _sessionWith(handler));
      await expectLater(
        items.get(itemId),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'frame-error'),
        ),
      );
      expect(
        await handler.heldStream.future.then((s) => s.peerReset),
        StreamResetCode.frameError,
      );
      handler.release.complete();
    },
  );

  test('a second writer\'s snapshot between edit and its result arrives first, in order', () async {
    final boards = BoardsHubClient(
      await _sessionWith(_DeskOpsHandler(fault: 'second-writer')),
    );
    final handle = await boards.open(id: itemId);
    addTearDown(handle.dispose);
    final changes = StreamIterator(handle.changes);
    await handle.edit(const ItemPatch(text: 'mine'));
    expect(await changes.moveNext(), isTrue);
    expect(changes.current.text, 'theirs');
    expect(await changes.moveNext(), isTrue);
    expect(changes.current.text, 'mine');
  });

  test('the message of DeskProblem holds the status and the code of a protocol problem, and no text of the peer (OT-SES-404)', () {
    const hostile = Problem(
      status: 503,
      title: '\u001b[31mred\nforged line',
      type: 'https://elsewhere.example/x',
    );
    expect(const DeskProblem(hostile).toString(), 'DeskProblem: 503');
    expect(
      DeskProblem(ProblemCodes.forbidden).toString(),
      'DeskProblem: 403 forbidden',
    );
  });

  test('a call in flight when the session ends fails with SessionCancelled, not missing-end (OT-SES-241, OT-SES-264)', () async {
    late DuplexSession transport;
    final items = await _start(
      fault: 'hold',
      wrap: (client) => transport = client,
    );
    final failed = expectLater(
      items.get(itemId),
      throwsA(isA<SessionCancelled>()),
    );
    await pump();
    // The connection is gone: no close code is written, and the reads of its streams end (OT-SES-264).
    (transport as LostConnection).loseConnection();
    await failed;
  });

  test('a call in flight when the peer closes the connection fails with SessionCancelled, and nothing ended the session but the peer (OT-SES-241)', () async {
    late _DeadConnection transport;
    final items = await _start(
      fault: 'hold',
      wrap: (client) => transport = _DeadConnection(client),
    );
    final failed = expectLater(
      items.get(itemId),
      throwsA(isA<SessionCancelled>().having((e) => e.cause, 'cause', isNull)),
    );
    await pump();
    transport.closeByPeer(SessionCloseCode.goingAway);
    await failed;
  });

  test('a call in flight when the client ends the session for a control stream it cannot read fails with SessionCancelled that holds the failure as its cause (OT-SES-264)', () async {
    late _DeadConnection transport;
    final items = await _start(
      fault: 'hold',
      wrap: (client) => transport = _DeadConnection(client),
    );
    final failure = StateError('the control stream failed');
    final failed = expectLater(
      items.get(itemId),
      throwsA(
        isA<SessionCancelled>().having((e) => e.cause, 'cause', same(failure)),
      ),
    );
    await pump();
    transport.failControl(failure);
    await failed;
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

  for (final code in ['token-provider-failed', 'connection-lost']) {
    test(
      'a PROBLEM whose type is the reserved $code is range (OT-SES-412)',
      () async {
        // A server never sends a reserved type, and the session server of this library answers it with 500 `internal-error`
        // (OT-SES-410): a hostile server is played by rewriting the `PROBLEM` that arrives.
        final items = await _start(
          fault: 'problem',
          wrap: (client) => _ReservedRewrite(client, code),
        );
        expect(
          () => items.get(itemId),
          throwsA(
            isA<StateError>().having((e) => e.message, 'message', 'range'),
          ),
        );
      },
    );
  }

  group(
    'a consumer that does not read bounds what the session layer reads',
    () {
      // OT-SES-351: a receiver applies backpressure by not reading. The in-memory transport queues
      // MemoryDuplexPair.streamFrameCapacity frames per direction, so the frames the server has written
      // are the frames the client has read plus that queue. Above the queue, the reader may hold one frame
      // delivered before the pause, one waiting in the controller and one in flight.
      const flood = 200;
      const queued = MemoryDuplexPair.streamFrameCapacity;
      const delivered = 1;
      const waitingInController = 1;
      const inFlight = 1;
      const upper = queued + delivered + waitingInController + inFlight;
      // A lower bound too: the queue filled, so the upper bound is not met vacuously before the server wrote.
      final bound = allOf(greaterThan(queued), lessThanOrEqualTo(upper));

      test(
        'a paused Watch stops reading and loses nothing on resume',
        () async {
          final handler = _DeskOpsHandler(flood: flood);
          final items = ItemsHubClient(await _sessionWith(handler));
          final received = <int>[];
          final first = Completer<void>();
          final done = Completer<void>();
          late final StreamSubscription<Tick> sub;
          sub = items.watch(itemId, const Empty()).listen((tick) {
            received.add(tick.count);
            if (!first.isCompleted) {
              first.complete();
            }
          }, onDone: done.complete);
          addTearDown(sub.cancel);
          await first.future;
          sub.pause();
          await _settle(() => handler.written);
          expect(handler.written, bound);
          sub.resume();
          await done.future;
          expect(received, [for (var i = 0; i < flood; i++) i]);
        },
      );

      test(
        'a paused push channel stops reading and loses nothing on resume',
        () async {
          final handler = _DeskOpsHandler(flood: flood);
          final items = ItemsHubClient(await _sessionWith(handler));
          final channel = await items.openClientChannel();
          final received = <int>[];
          final first = Completer<void>();
          final done = Completer<void>();
          late final StreamSubscription<ItemsHubPush> sub;
          sub = channel.pushes.listen((push) {
            received.add((push as ItemsHubNotify).value.count);
            if (!first.isCompleted) {
              first.complete();
            }
          }, onDone: done.complete);
          addTearDown(sub.cancel);
          await first.future;
          sub.pause();
          await _settle(() => handler.written);
          expect(handler.written, bound);
          sub.resume();
          await done.future;
          expect(received, [for (var i = 0; i < flood; i++) i]);
        },
      );

      test(
        'a record handle nobody listens to does not keep every snapshot',
        () async {
          final handler = _DeskOpsHandler(flood: flood);
          final boards = BoardsHubClient(await _sessionWith(handler));
          final handle = await boards.open(id: itemId);
          addTearDown(handle.dispose);
          await _settle(() => handler.written);
          expect(handler.written, bound);
          final texts = await handle.changes.map((item) => item.text).toList();
          expect(texts, [for (var i = 0; i < flood; i++) 'change $i']);
        },
      );

      test('a record handle whose consumer paused stops reading', () async {
        final handler = _DeskOpsHandler(flood: flood);
        final boards = BoardsHubClient(await _sessionWith(handler));
        final handle = await boards.open(id: itemId);
        addTearDown(handle.dispose);
        final first = Completer<void>();
        final sub = handle.changes.listen((_) {
          if (!first.isCompleted) {
            first.complete();
          }
        });
        addTearDown(sub.cancel);
        await first.future;
        sub.pause();
        await _settle(() => handler.written);
        expect(handler.written, bound);
      });

      group('dispose of a record handle completes', () {
        Future<(_DeskOpsHandler, ItemHandle)> open() async {
          final handler = _DeskOpsHandler();
          final boards = BoardsHubClient(await _sessionWith(handler));
          return (handler, await boards.open(id: itemId));
        }

        test('when nobody listened', () async {
          final (handler, handle) = await open();
          await handle.dispose();
          expect(await handler.resetSeen.future, StreamResetCode.cancel);
        });

        test('when a listener is active', () async {
          final (handler, handle) = await open();
          final done = Completer<void>();
          handle.changes.listen((_) {}, onDone: done.complete);
          await handle.dispose();
          await done.future;
          expect(await handler.resetSeen.future, StreamResetCode.cancel);
        });

        test('when the listener is paused', () async {
          final (handler, handle) = await open();
          handle.changes.listen((_) {}).pause();
          await handle.dispose();
          expect(await handler.resetSeen.future, StreamResetCode.cancel);
        });

        test('when the listener cancelled', () async {
          final (handler, handle) = await open();
          await handle.changes.listen((_) {}).cancel();
          await handle.dispose();
          expect(await handler.resetSeen.future, StreamResetCode.cancel);
        });
      });

      // OT-SES-705: a client stops following a record by resetting the stream. The spec does not say that
      // cancelling a subscription does (OpenTransport issue 59), so only dispose resets.
      group('cancelling changes does not reset the record stream', () {
        Future<void> expectEditStillWorks(
          Future<void> Function(ItemHandle handle) cancelChanges,
        ) async {
          final handler = _DeskOpsHandler();
          final boards = BoardsHubClient(await _sessionWith(handler));
          final handle = await boards.open(id: itemId);
          await cancelChanges(handle);
          await handle.edit(const ItemPatch(text: 'two'));
          expect(await handler.patchSeen[1].future, 'two');
          expect(handler.resetSeen.isCompleted, isFalse);
          await handle.dispose();
          expect(await handler.resetSeen.future, StreamResetCode.cancel);
        }

        test('changes.first', () async {
          await expectEditStillWorks((handle) async {
            final next = handle.changes.first;
            await handle.edit(const ItemPatch(text: 'one'));
            expect((await next).text, 'one');
          });
        });

        test('await for with break', () async {
          await expectEditStillWorks((handle) async {
            final loop = () async {
              await for (final change in handle.changes) {
                expect(change.text, 'one');
                break;
              }
            }();
            await handle.edit(const ItemPatch(text: 'one'));
            await loop;
          });
        });
      });

      test('a Watch paused and then cancelled resets cancel', () async {
        final handler = _DeskOpsHandler(fault: 'cancel');
        final items = ItemsHubClient(await _sessionWith(handler));
        final received = Completer<void>();
        final sub = items.watch(itemId, const Empty()).listen((_) {
          if (!received.isCompleted) {
            received.complete();
          }
        });
        await received.future;
        sub.pause();
        await sub.cancel();
        await _expectCancelReset(handler);
      });

      test('a push channel paused and then cancelled resets cancel', () async {
        final handler = _DeskOpsHandler(fault: 'cancel');
        final items = ItemsHubClient(await _sessionWith(handler));
        final channel = await items.openClientChannel();
        final received = Completer<void>();
        final sub = channel.pushes.listen((_) {
          if (!received.isCompleted) {
            received.complete();
          }
        });
        await received.future;
        sub.pause();
        await sub.cancel();
        await _expectCancelReset(handler);
      });
    },
  );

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
    await _expectCancelReset(handler);
  });
}

Future<void> _expectCancelReset(_DeskOpsHandler handler) async {
  expect((await handler.heldStream.future).peerReset, StreamResetCode.cancel);
  handler.release.complete();
}

/// Lets the in-memory session run until [progress] stops changing across one turn of the event
/// loop. The transport is deterministic and timer-free, so this is quiescence, not a wait for time.
Future<void> _settle(int Function() progress) async {
  var last = -1;
  while (progress() != last) {
    last = progress();
    await pump();
  }
}

Future<ItemsHubClient> _start({
  String? fault,
  DuplexSession Function(DuplexSession client)? wrap,
}) async {
  final session = await _session(fault: fault, wrap: wrap);
  return ItemsHubClient(session);
}

Future<BoardsHubClient> _startBoards({bool emitChange = false}) async {
  final session = await _session(emitChange: emitChange);
  return BoardsHubClient(session);
}

Future<SessionClient> _session({
  bool emitChange = false,
  String? fault,
  DuplexSession Function(DuplexSession client)? wrap,
}) => _sessionWith(
  _DeskOpsHandler(emitChange: emitChange, fault: fault),
  wrap: wrap,
);

Future<SessionClient> _sessionWith(
  _DeskOpsHandler handler, {
  DuplexSession Function(DuplexSession client)? wrap,
}) async {
  final harness = SessionHarness.startReady(
    catalog: _DeskOpsCatalog(),
    handler: handler,
  );
  addTearDown(harness.dispose);
  final session = SessionClient(
    transport: wrap == null
        ? harness.duplex.client
        : wrap(harness.duplex.client),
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
  _DeskOpsHandler({this.emitChange = false, this.fault, this.flood = 0});

  final bool emitChange;
  final String? fault;

  /// How many numbered messages (watch ticks, pushes, record changes) the call writes without waiting.
  final int flood;

  /// The numbered messages written so far; a write returns only when the transport has queued it.
  int written = 0;
  final Completer<StreamResetCode?> resetSeen = Completer<StreamResetCode?>();

  /// The server stream of a `cancel` Watch or client channel. The client finished its direction
  /// after `END` (OT-SES-330), so a server read ends at that FIN and cannot see the later reset: a
  /// test reads this stream's reset code after cancelling.
  final Completer<DuplexStream> heldStream = Completer<DuplexStream>();

  /// Ends a `cancel` Watch or client channel handler.
  final Completer<void> release = Completer<void>();

  /// Completes with the text of the n-th record patch the server read.
  final List<Completer<String>> patchSeen = [
    for (var i = 0; i < 4; i++) Completer<String>(),
  ];
  int _patches = 0;

  @override
  Future<void> handle(OperationCall operation) async {
    switch (operation.operation.key) {
      case 'v1/items/get/{id}' when fault == 'hold':
        // The call is in flight until the session ends or the client cancels.
        await operation.cancellation;
      case 'v1/items/get/{id}' when fault == 'reset':
        await operation.stream.reset(StreamResetCode.refused);
      case 'v1/items/get/{id}' when fault == 'garbage':
        heldStream.complete(operation.stream);
        await operation.stream.write(Uint8List.fromList(const [0xff]));
        await release.future;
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
        if (fault == 'problem') {
          await operation.writeProblem(ProblemCodes.forbidden);
          return;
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
      case 'v1/items/watch/{id}' when flood > 0:
        for (var i = 0; i < flood; i++) {
          await operation.writeMessage(
            _encode(
              operation.codec,
              Tick(count: i),
              TickCodec.writeJson,
              TickCodec.writeMessagePack,
            ),
          );
          written++;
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
          heldStream.complete(operation.stream);
          await release.future;
          return;
        }
        await operation.writeEnd();
      case 'v1/items/client' when fault == 'cancel':
        heldStream.complete(operation.stream);
        await operation.writePush(
          'v1/items/notify',
          _encode(
            operation.codec,
            const Tick(count: 3),
            TickCodec.writeJson,
            TickCodec.writeMessagePack,
          ),
        );
        await release.future;
      case 'v1/items/client' when flood > 0:
        for (var i = 0; i < flood; i++) {
          await operation.writePush(
            'v1/items/notify',
            _encode(
              operation.codec,
              Tick(count: i),
              TickCodec.writeJson,
              TickCodec.writeMessagePack,
            ),
          );
          written++;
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
        if (flood > 0) {
          for (var i = 0; i < flood; i++) {
            await operation.writeMessage(
              _encode(
                operation.codec,
                Item(id: id, text: 'change $i'),
                ItemCodec.writeJson,
                ItemCodec.writeMessagePack,
              ),
            );
            written++;
          }
          await operation.writeEnd();
          return;
        }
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
            if (!resetSeen.isCompleted) {
              resetSeen.complete(operation.stream.peerReset);
            }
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
          patchSeen[_patches++].complete(text);
          if (fault == 'second-writer') {
            // Another writer's change is published before this patch's result (OT-SES-701).
            await operation.writeMessage(
              _encode(
                operation.codec,
                Item(id: id, text: 'theirs'),
                ItemCodec.writeJson,
                ItemCodec.writeMessagePack,
              ),
            );
          }
          await operation.writeMessage(
            _encode(
              operation.codec,
              Item(id: id, text: text),
              ItemCodec.writeJson,
              ItemCodec.writeMessagePack,
            ),
          );
        }
      case 'v1/items/upload':
        var sum = 0;
        while (true) {
          final read = await SessionFrames.read(
            operation.stream,
            operation.transport,
          );
          final frame = read.frame!;
          if (frame.type == FrameType.end) {
            break;
          }
          sum += _decode<Tick>(
            operation.codec,
            frame.payload,
            TickCodec.readJson,
            TickCodec.readMessagePack,
          ).count;
        }
        await operation.writeMessage(
          _encode(
            operation.codec,
            Tick(count: sum),
            TickCodec.writeJson,
            TickCodec.writeMessagePack,
          ),
        );
        await operation.writeEnd();
      case 'v1/items/chat/{id}':
        while (true) {
          final read = await SessionFrames.read(
            operation.stream,
            operation.transport,
          );
          final frame = read.frame!;
          if (frame.type == FrameType.end) {
            break;
          }
          final item = _decode<Item>(
            operation.codec,
            frame.payload,
            ItemCodec.readJson,
            ItemCodec.readMessagePack,
          );
          await operation.writeMessage(
            _encode(
              operation.codec,
              Item(id: item.id, text: '${item.text}!'),
              ItemCodec.writeJson,
              ItemCodec.writeMessagePack,
            ),
          );
        }
        await operation.writeEnd();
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

/// A client transport on which every `PROBLEM` that the server wrote reads as a problem of the reserved type [code]
/// (OT-SES-412): a server that sends what no server sends.
final class _ReservedRewrite extends ForwardingDuplexSession {
  _ReservedRewrite(super.inner, this.code);

  final String code;

  @override
  Future<DuplexStream> openStream() async =>
      _ReservedRewriteStream(await super.openStream(), this);
}

final class _ReservedRewriteStream extends ForwardingDuplexStream {
  _ReservedRewriteStream(super.inner, this._session);

  final _ReservedRewrite _session;

  @override
  Future<Uint8List?> read() async {
    final raw = await super.read();
    if (raw == null || raw.isEmpty || raw[0] != FrameType.problem.wire) {
      return raw;
    }
    return FrameBytes.encodePayload(
      FrameType.problem,
      _session.codec,
      (take) => ProtocolCodec.writeProblem(
        _session.codec,
        Problem(
          status: 503,
          title: _session.code,
          type: 'https://opentransport.dev/problems/${_session.code}',
        ),
        take,
      ),
    );
  }
}

/// A connection that ends under a client: the peer closes it with a code, or its control stream fails. The reads of every stream
/// end, as they do on a transport that is gone.
final class _DeadConnection extends ForwardingDuplexSession {
  _DeadConnection(super.inner);

  final Completer<void> _ended = Completer<void>();
  final Completer<Error> _controlFailure = Completer<Error>();
  SessionCloseCode? _peerCode;

  /// The peer closes the connection with [code].
  void closeByPeer(SessionCloseCode code) {
    _peerCode = code;
    _ended.complete();
  }

  /// Reading the control stream fails with [error].
  void failControl(Error error) {
    _controlFailure.complete(error);
    _ended.complete();
  }

  @override
  SessionCloseCode? get closeCode => _peerCode ?? super.closeCode;

  @override
  DuplexStream get control =>
      _DeadStream(super.control, _ended.future, _controlFailure.future);

  @override
  Future<DuplexStream> openStream() async =>
      _DeadStream(await super.openStream(), _ended.future, null);
}

final class _DeadStream extends ForwardingDuplexStream {
  _DeadStream(super.inner, this._ended, this._failure);

  final Future<void> _ended;
  final Future<Error>? _failure;

  @override
  Future<Uint8List?> read() => Future.any([
    super.read(),
    ?_failure?.then<Uint8List?>((error) => throw error),
    if (_failure == null) _ended.then<Uint8List?>((_) => null),
  ]);
}
