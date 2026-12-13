// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The five record-hub scenarios of `conformance/scenarios/record-hub.json` (OpenTransport.NET PR 172) through the
// generated client of the spec's own scenario catalog, against a scripted record hub on the in-memory session:
// stale-patch-conflict, refused-patch-kept-open, patch-validation, deleted-by-another-writer, stop-watching.
@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../../open_transport/test/session/support/harness.dart';
import 'fixtures/out/session_scenarios/session_scenarios.dart';

final UuidValue _boardId = UuidValue.fromString(
  '5f0c8a1e-2b3d-4c5e-8f9a-0b1c2d3e4f50',
);

void main() {
  for (final transport in SessionTransportKind.values) {
    group('record-hub.json on ${transport.name}', () {
      test('stale-patch-conflict: a typed 409, the stream ends, a new OPEN resynchronises', () async {
        final hub = _BoardHub();
        final boards = await _start(hub, transport);
        final handle = await boards.open(id: _boardId);
        addTearDown(handle.dispose);
        expect(handle.snapshot, _board('Plan', 0));
        hub.failNext = const Problem(
          status: 409,
          title: 'Board is closed',
          type: 'https://app.example/problems/board-closed',
        );
        final changes = handle.changes.toList();
        await handle.edit(const BoardPatch(title: null, votes: 1));
        await expectLater(
          changes,
          throwsA(
            isA<SessionScenariosProblem>()
                .having((e) => e.problem.status, 'status', 409)
                .having(
                  (e) => e.problem.type,
                  'type',
                  'https://app.example/problems/board-closed',
                ),
          ),
        );
        final again = await boards.open(id: _boardId);
        addTearDown(again.dispose);
        expect(again.snapshot, _board('Plan', 0));
      });

      test('refused-patch-kept-open: boardRejected in band, the next patch applies', () async {
        final hub = _BoardHub();
        final boards = await _start(hub, transport);
        final handle = await boards.open(id: _boardId);
        addTearDown(handle.dispose);
        final changes = StreamIterator(handle.changes);
        hub.rejectNext = 'title too long';
        await handle.edit(
          const BoardPatch(title: 'A very long title', votes: null),
        );
        expect(await changes.moveNext(), isTrue);
        expect(
          changes.current,
          isA<BoardRejected>()
              .having((r) => r.id, 'id', _boardId)
              .having((r) => r.reason, 'reason', 'title too long'),
        );
        await handle.edit(const BoardPatch(title: 'Short', votes: null));
        expect(await changes.moveNext(), isTrue);
        expect(changes.current, _board('Short', 0));
      });

      test(
        'patch-validation: a typed 422 with the member path, the hub remains',
        () async {
          final hub = _BoardHub();
          final boards = await _start(hub, transport);
          final handle = await boards.open(id: _boardId);
          addTearDown(handle.dispose);
          hub.failNext = ProblemCodes.create(
            422,
            'validation',
            errors: const [
              ProblemError(
                message: 'Votes cannot be negative.',
                path: '/votes',
              ),
            ],
          );
          final changes = handle.changes.toList();
          await handle.edit(const BoardPatch(title: null, votes: -1));
          await expectLater(
            changes,
            throwsA(
              isA<SessionScenariosProblem>()
                  .having((e) => e.problem.status, 'status', 422)
                  .having((e) => e.problem.title, 'title', 'validation')
                  .having(
                    (e) => e.problem.errors.single.path,
                    'path',
                    '/votes',
                  ),
            ),
          );
          final again = await boards.open(id: _boardId);
          addTearDown(again.dispose);
          expect(again.snapshot, _board('Plan', 0));
        },
      );

      test(
        'deleted-by-another-writer: the deletion case, then the changes end',
        () async {
          final hub = _BoardHub();
          final boards = await _start(hub, transport);
          final handle = await boards.open(id: _boardId);
          addTearDown(handle.dispose);
          final changes = handle.changes.toList();
          await hub.watching.future;
          await hub.deleteRecord(_boardId);
          expect(await changes, [
            isA<BoardDeleted>().having((d) => d.id, 'id', _boardId),
          ]);
          expect(handle.session.closeCode, isNull);
        },
      );

      test('stop-watching: dispose resets cancel and ends the changes with no close code', () async {
        final hub = _BoardHub();
        final boards = await _start(hub, transport);
        final handle = await boards.open(id: _boardId);
        final done = Completer<void>();
        handle.changes.listen(
          (_) {},
          onError: (Object e) => fail('an error after dispose: $e'),
          onDone: done.complete,
        );
        await handle.dispose();
        await done.future;
        expect(await hub.cancelled.future, StreamResetCode.cancel);
        expect(handle.session.closeCode, isNull);
      });
    });
  }
}

Board _board(String title, int votes) =>
    Board(id: _boardId, title: title, votes: votes);

Future<BoardsHubClient> _start(
  _BoardHub hub,
  SessionTransportKind transport,
) async {
  final harness = SessionHarness.startReady(
    transport: transport,
    catalog: _BoardsCatalog(),
    handler: hub,
  );
  addTearDown(harness.dispose);
  final session = SessionClient(
    transport: harness.duplex.client,
    options: SessionClientOptions(
      catalogVersion: '2.1',
      clock: harness.time,
      enableAutoRefresh: false,
    ),
    tokens: (_) async => 'member',
  );
  addTearDown(session.dispose);
  await session.handshake();
  return BoardsHubClient(session);
}

final class _BoardsCatalog implements OperationCatalog {
  @override
  String get version => '2.1';

  @override
  OperationDescriptor? tryGet(String key) => key == 'v1/boards/open/{id}'
      ? OperationDescriptor(
          key: 'v1/boards/open/{id}',
          shape: CallShape.duplex,
          parameters: const [ParameterSlot('id', SlotKind.nullableUuid)],
          roles: const ['member'],
        )
      : null;
}

/// A scripted record hub for `v1/boards/open/{id}`: one record, the `app` steps of the scenarios as fields.
final class _BoardHub implements OperationHandler {
  String _title = 'Plan';
  int _votes = 0;
  final List<OperationCall> _live = [];

  /// The `fail` and `fail-validation` steps: the next patch ends the stream with this problem.
  Problem? failNext;

  /// The `refuse-patch-in-band` step: the next patch is answered with `boardRejected` and this reason.
  String? rejectNext;

  /// Completes when the first stream follows the record, so a `delete-record` step reaches it.
  final Completer<void> watching = Completer<void>();

  /// Completes with the reset code when a client stops watching.
  final Completer<StreamResetCode?> cancelled = Completer<StreamResetCode?>();

  /// The `delete-record` step: every live stream gets the deletion case, then `END` (OT-SES-704).
  Future<void> deleteRecord(UuidValue id) async {
    for (final call in List.of(_live)) {
      _live.remove(call);
      await call.writeMessage(_encode(call.codec, BoardDeleted(id: id)));
      await call.writeEnd();
    }
  }

  @override
  Future<void> handle(OperationCall operation) async {
    final id = switch (operation.open.parameters.single.value) {
      UuidSlotValue(:final value) => value,
      _ => throw StateError('the scenarios open by id'),
    };
    await operation.writeMessage(
      _encode(operation.codec, Board(id: id, title: _title, votes: _votes)),
    );
    _live.add(operation);
    if (!watching.isCompleted) {
      watching.complete();
    }
    while (true) {
      final read = await SessionFrames.read(
        operation.stream,
        operation.transport,
      );
      final frame = read.frame;
      if (frame == null) {
        _live.remove(operation);
        if (!cancelled.isCompleted && operation.stream.peerReset != null) {
          cancelled.complete(operation.stream.peerReset);
        }
        return;
      }
      if (frame.type == FrameType.end) {
        // A client END keeps the watch (client-end-keeps-watching); the scenarios here never send one.
        continue;
      }
      if (!_live.contains(operation)) {
        // Deleted: a later patch is not applied.
        continue;
      }
      final patch = _decode(operation.codec, frame.payload) as BoardPatch;
      final problem = failNext;
      if (problem != null) {
        failNext = null;
        _live.remove(operation);
        await operation.writeProblem(problem);
        return;
      }
      final reason = rejectNext;
      if (reason != null) {
        rejectNext = null;
        await operation.writeMessage(
          _encode(operation.codec, BoardRejected(id: id, reason: reason)),
        );
        continue;
      }
      _title = patch.title ?? _title;
      _votes = patch.votes ?? _votes;
      for (final call in List.of(_live)) {
        await call.writeMessage(
          _encode(call.codec, Board(id: id, title: _title, votes: _votes)),
        );
      }
    }
  }
}

Uint8List _encode(SessionCodecKind codec, BoardOutput value) {
  switch (codec) {
    case SessionCodecKind.json:
      final w = JsonWriter();
      expect(BoardOutputCodec.writeJson(w, value), WireReason.none);
      return w.toBytes();
    case SessionCodecKind.messagePack:
      final w = MessagePackWriter();
      expect(BoardOutputCodec.writeMessagePack(w, value), WireReason.none);
      return w.toBytes();
  }
}

BoardInput _decode(SessionCodecKind codec, Uint8List bytes) {
  final value = switch (codec) {
    SessionCodecKind.json => BoardInputCodec.readJson(JsonReader(bytes)),
    SessionCodecKind.messagePack => BoardInputCodec.readMessagePack(
      MessagePackReader(bytes),
    ),
  };
  return value ?? (throw StateError('BoardInput did not decode'));
}
