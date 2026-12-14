// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// OT-SES-332: a server follows a `PROBLEM` sent before the client's `END` with a reset with `cancel`, and sends none
/// when the `END` was read (issue 100). The `PROBLEM` here is the handler's own, not one of the refusals of the
/// session layer.
void main() {
  for (final transport in SessionTransportKind.values) {
    group('a PROBLEM written by a handler on ${transport.name}', () {
      test(
        'before the client END is followed by a reset with cancel',
        () async {
          final handler = _ProblemHandler(readEndFirst: false);
          final harness = SessionHarness.startReady(
            transport: transport,
            handler: handler,
          );
          addTearDown(harness.dispose);
          await harness.handshake();
          final stream = await harness.openGet();
          final frame = await harness.readStream(stream);
          expect(frame?.type, FrameType.problem);
          expect(harness.readProblem(frame!).status, 403);
          // The reset follows the PROBLEM and the finish: one yield runs the rest of the server's write.
          await pump();
          expect(stream.peerReset, StreamResetCode.cancel);
        },
      );

      test('after the client END was read is not', () async {
        final handler = _ProblemHandler(readEndFirst: true);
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
        await pump();
        expect(stream.peerReset, isNull);
      });
    });
  }
}

/// A handler that refuses every call with 403, before it reads the client direction or after it read the `END`.
final class _ProblemHandler implements OperationHandler {
  _ProblemHandler({required this.readEndFirst});

  final bool readEndFirst;

  @override
  Future<void> handle(OperationCall operation) async {
    if (readEndFirst) {
      final raw = await operation.stream.read();
      expect(raw?[0], FrameType.end.wire);
    }
    await operation.writeProblem(ProblemCodes.forbidden);
  }
}
