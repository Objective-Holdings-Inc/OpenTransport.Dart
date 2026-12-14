@TestOn('vm || wasm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// OT-SES-410 and OT-SES-412: a handler whose problem has a `type` that a client reserves for the problems it builds itself
/// is answered with 500 `internal-error`, whatever the status, title and other members of its problem; a problem of another
/// `type` goes out as the handler wrote it.
void main() {
  for (final transport in SessionTransportKind.values) {
    group('a handler problem on ${transport.name}', () {
      for (final code in ['token-provider-failed', 'connection-lost']) {
        test(
          'whose type is the reserved $code is answered with 500 internal-error',
          () async {
            final handler = _ProblemHandler(
              Problem(
                status: 409,
                title: 'a title of the handler',
                type: 'https://opentransport.dev/problems/$code',
                detail: 'what the handler said',
              ),
            );
            final harness = SessionHarness.startReady(
              transport: transport,
              handler: handler,
            );
            addTearDown(harness.dispose);
            await harness.handshake();
            final stream = await harness.openGet();
            await harness.writeEnd(stream);
            final frame = await harness.readStream(stream);
            expect(frame?.type, FrameType.problem);
            final problem = harness.readProblem(frame!);
            expect(problem.status, 500);
            expect(problem.title, 'internal-error');
            expect(
              problem.type,
              'https://opentransport.dev/problems/internal-error',
            );
            expect(problem.detail, isNull);
            expect(problem.errors, isEmpty);
          },
        );
      }

      test('written to the stream of the call as a frame, and through endWithProblem, is answered with 500 internal-error as well', () async {
        for (final handler in [
          _RawProblemHandler(
            ProblemCodes.create(503, 'connection-lost'),
            terminal: true,
          ),
          _RawProblemHandler(
            ProblemCodes.create(503, 'connection-lost'),
            terminal: false,
          ),
          _EndWithProblemHandler(
            ProblemCodes.create(503, 'token-provider-failed'),
          ),
        ]) {
          final harness = SessionHarness.startReady(
            transport: transport,
            handler: handler,
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final stream = await harness.openGet();
          await harness.writeEnd(stream);
          final frame = await harness.readStream(stream);
          expect(frame?.type, FrameType.problem, reason: '$handler');
          final problem = harness.readProblem(frame!);
          expect(problem.status, 500, reason: '$handler');
          expect(problem.title, 'internal-error', reason: '$handler');
        }
      });

      test('written together with another frame, or cut, is refused: a write is one frame', () async {
        for (final handler in [
          _TwoFramesHandler(cut: false),
          _TwoFramesHandler(cut: true),
        ]) {
          final harness = SessionHarness.startReady(
            transport: transport,
            handler: handler,
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final stream = await harness.openGet();
          await harness.writeEnd(stream);
          await handler.done.future.timeout(const Duration(seconds: 5));
          expect(handler.error, isA<ArgumentError>(), reason: '$handler');
        }
      });

      test(
        'whose type only looks like a reserved one goes out as written',
        () async {
          const written = Problem(
            status: 403,
            title: 'unavailable',
            type: 'https://opentransport.dev/problems/connection-lost/',
          );
          final harness = SessionHarness.startReady(
            transport: transport,
            handler: _ProblemHandler(written),
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final stream = await harness.openGet();
          await harness.writeEnd(stream);
          final frame = await harness.readStream(stream);
          final problem = harness.readProblem(frame!);
          expect(problem.status, 403);
          expect(problem.type, written.type);
          expect(problem.title, written.title);
        },
      );
    });
  }
}

final class _ProblemHandler implements OperationHandler {
  _ProblemHandler(this.problem);

  final Problem problem;

  @override
  Future<void> handle(OperationCall operation) async {
    final raw = await operation.stream.read();
    expect(raw?[0], FrameType.end.wire);
    await operation.writeProblem(problem);
  }
}

/// A handler that builds the frame of a `PROBLEM` itself and writes it to the stream of the call, as the terminal frame
/// and as an ordinary write.
final class _RawProblemHandler implements OperationHandler {
  _RawProblemHandler(this.problem, {required this.terminal});

  final Problem problem;

  /// Whether the frame is written as the terminal frame of the stream, or as an ordinary write.
  final bool terminal;

  @override
  Future<void> handle(OperationCall operation) async {
    final raw = await operation.stream.read();
    expect(raw?[0], FrameType.end.wire);
    await operation.stream.write(
      FrameBytes.encodePayload(
        FrameType.problem,
        operation.codec,
        (take) => ProtocolCodec.writeProblem(operation.codec, problem, take),
      ),
      terminal: terminal,
    );
  }
}

/// A handler that ends its call with [OperationCall.endWithProblem].
final class _EndWithProblemHandler implements OperationHandler {
  _EndWithProblemHandler(this.problem);

  final Problem problem;

  @override
  Future<void> handle(OperationCall operation) async {
    final raw = await operation.stream.read();
    expect(raw?[0], FrameType.end.wire);
    await operation.endWithProblem(
      problem,
      clock: const SystemSessionClock(),
      deadline: const Duration(seconds: 5),
      sessionEnded: Completer<void>().future,
      sessionIsEnding: () => false,
      handlerDone: Future<void>.value(),
    );
  }
}

/// A handler that writes a reserved `PROBLEM` after a `MESSAGE` in one write, or a `PROBLEM` frame that is cut.
final class _TwoFramesHandler implements OperationHandler {
  _TwoFramesHandler({required this.cut});

  final bool cut;
  final Completer<void> done = Completer<void>();
  Object? error;

  @override
  Future<void> handle(OperationCall operation) async {
    final raw = await operation.stream.read();
    expect(raw?[0], FrameType.end.wire);
    final problem = FrameBytes.encodePayload(
      FrameType.problem,
      operation.codec,
      (take) => ProtocolCodec.writeProblem(
        operation.codec,
        ProblemCodes.create(503, 'connection-lost'),
        take,
      ),
    );
    final bytes = cut
        ? Uint8List.sublistView(problem, 0, problem.length - 1)
        : Uint8List.fromList([
            ...FrameBytes.encode(SessionFrame(FrameType.message, Uint8List(1))),
            ...problem,
          ]);
    try {
      await operation.stream.write(bytes);
    } on Object catch (e) {
      error = e;
    } finally {
      done.complete();
    }
  }
}
