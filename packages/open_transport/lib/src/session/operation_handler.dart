import 'dart:async';
import 'dart:typed_data';

import 'call_shape.dart';
import 'duplex.dart';
import 'frame_bytes.dart';
import 'frame_codec.dart';
import 'frame_reason.dart';
import 'frame_type.dart';
import 'open.dart';
import 'operation_descriptor.dart';
import 'problem.dart';
import 'problem_codes.dart';
import 'problem_members.dart';
import 'protocol_codec.dart';
import 'reserved_problem_types.dart';
import 'session_cancelled.dart';
import 'session_clock.dart';
import 'session_codec_kind.dart';
import 'session_frame.dart';
import 'session_limits.dart';
import 'session_principal.dart';
import 'session_transport_kind.dart';
import 'stream_reset_code.dart';

/// The application handler of an accepted `OPEN`. The session layer keeps one open client channel per hub (OT-SES-612)
/// and reads the client direction of a channel itself (OT-SES-320): a handler of a channel must not read its stream, and
/// it must return when [OperationCall.cancellation] completes or its writes fail, or the channel cannot be opened again.
/// A reset by the client, at any time, cancels the call ([DuplexStream.whenPeerReset], OT-SES-501). The hub's own queue
/// (`SessionServer.push`, OT-SES-613) writes to the same call; when it ends the channel (the hub ended, or
/// `client-too-slow`) the call is cancelled too.
abstract interface class OperationHandler {
  /// Runs the call. The session layer has already judged the `OPEN` (OT-SES-310, 311, 316, 312 and, for a client channel,
  /// 313).
  Future<void> handle(OperationCall operation);
}

/// One accepted operation stream.
final class OperationCall {
  /// Builds a call the session layer has accepted.
  OperationCall({
    required this.operation,
    required this.open,
    required this.principal,
    required DuplexStream stream,
    required this.codec,
    required this.transport,
  }) : _inner = stream;

  /// The catalog descriptor.
  final OperationDescriptor operation;

  /// The `OPEN`.
  final Open open;

  /// The principal at `OPEN` time. A unary or client-stream call keeps this across a refresh (OT-SES-253).
  final SessionPrincipal principal;

  /// The stream. Writes, finish and reset go through this call's gate. A terminal `PROBLEM` is written with
  /// [writeProblem], which also follows it with the reset of OT-SES-332 when the client's `END` was not read.
  late final DuplexStream stream = _GatedStream(this, _inner);

  /// The session codec.
  final SessionCodecKind codec;

  /// The session transport.
  final SessionTransportKind transport;

  final DuplexStream _inner;
  final _write = _CallMutex();
  final Completer<void> _cancelled = Completer<void>();
  int _rejudgeEntries = 0;
  bool _teardownRequested = false;
  void Function()? _teardownAction;
  bool _ended = false;
  bool _abandoned = false;
  bool _sealed = false;
  bool _endingOwned = false;

  bool _isEnd(Uint8List raw) {
    final decoded = FrameCodec.tryRead(
      raw,
      transport,
      SessionLimits.messagePayload,
    );
    return decoded.reason == FrameReason.none &&
        decoded.consumed == raw.length &&
        decoded.frame?.type == FrameType.end;
  }

  /// Whether the client's `END` was read: a client channel's was by the session layer, any other call's by the handler.
  bool _clientEnded = false;

  /// Whether the session layer has cancelled this call (a demote of OT-SES-253, or a reset of a client channel).
  bool get isCancelled => _cancelled.isCompleted;

  /// Completes when [isCancelled] becomes true.
  Future<void> get cancellation => _cancelled.future;

  /// Cancels the handler so it stops writing; does not write a terminal frame.
  void cancel() {
    if (!_cancelled.isCompleted) {
      _cancelled.complete();
    }
  }

  /// Writes one `MESSAGE` whose payload is already encoded.
  Future<void> writeMessage(Uint8List payload) =>
      _writeFrame(FrameBytes.encode(SessionFrame(FrameType.message, payload)));

  /// Writes one `PUSH` whose [value] is already encoded (OT-SES-611).
  Future<void> writePush(String operation, Uint8List value) => _writeFrame(
    FrameBytes.encodePayload(
      FrameType.push,
      codec,
      (take) => ProtocolCodec.writePush(codec, operation, value, take),
    ),
  );

  /// Writes `END` and finishes this direction.
  Future<void> writeEnd() => _write.run(() async {
    _throwIfNotWritable();
    await _inner.write(
      FrameBytes.encode(SessionFrame.end),
      abandon: cancellation,
    );
    await _inner.finish();
    _ended = true;
  });

  /// Writes a terminal `PROBLEM` and finishes this direction.
  ///
  /// A [problem] whose `type` is one of the two that a client reserves for the problems it builds itself (OT-SES-412) is
  /// answered with 500 `internal-error` instead (OT-SES-410), here, in [endWithProblem] and in a `PROBLEM` frame written to
  /// [stream]: a client refuses a reserved `type` whatever the rest of the problem says, and the server's application is not
  /// trusted to know that.
  Future<void> writeProblem(Problem problem) => _write.run(() async {
    _throwIfNotWritable();
    await _writeTerminal(problem, abandon: cancellation);
  });

  /// Cancels the call, then writes one terminal [problem] on the write gate.
  ///
  /// The in-flight write is cancelled first. The gate, [handlerDone], and the
  /// terminal `PROBLEM` write then share one [deadline] on [clock] (OT-SES-259).
  /// If that bound expires, the stream is reset `internal-error` and marked
  /// abandoned, and no `PROBLEM` is written. [sessionIsEnding] abandons the wait
  /// without that reset. [requestTeardown] does not seal the gate while this
  /// entry is in flight.
  Future<void> endWithProblem(
    Problem problem, {
    required SessionClock clock,
    required Duration deadline,
    required Future<void> sessionEnded,
    required bool Function() sessionIsEnding,
    required Future<void> handlerDone,
  }) async {
    if (_abandoned || _ended) {
      return;
    }
    enterRejudge();
    try {
      cancel();
      _endingOwned = true;
      if (sessionIsEnding()) {
        return;
      }
      final bound = Completer<void>();
      final timer = clock.schedule(deadline, () {
        if (!bound.isCompleted) {
          bound.complete();
        }
      });
      _Held? held;
      try {
        final acquired = await _write.acquire(
          until: bound.future,
          sessionEnded: sessionEnded,
        );
        if (acquired is! _Held || sessionIsEnding()) {
          if (acquired is _Held) {
            acquired.release();
          }
          if (acquired is _BoundExpired && !sessionIsEnding()) {
            await _abandonReset();
          }
          return;
        }
        held = acquired;
        held.release();
        held = null;
        final wait = await _waitFor(handlerDone, bound.future, sessionEnded);
        if (wait == _WaitKind.session || sessionIsEnding()) {
          return;
        }
        if (wait == _WaitKind.bound) {
          await _abandonReset();
          return;
        }
        if (_ended || _abandoned) {
          return;
        }
        try {
          await _write.run(() async {
            if (_ended || _abandoned || _sealed || sessionIsEnding()) {
              return;
            }
            if (bound.isCompleted) {
              await _abandonReset();
              return;
            }
            await _writeTerminal(
              problem,
              abandon: Future.any<void>([bound.future, sessionEnded]),
            );
            _ended = true;
          });
        } on SessionCancelled {
          if (!sessionIsEnding() && !_abandoned) {
            await _abandonReset();
          }
        }
      } finally {
        timer.cancel();
        held?.release();
      }
    } finally {
      _endingOwned = false;
      leaveRejudge();
    }
  }

  /// Marks this call as inside a re-judge so [requestTeardown] waits for it.
  void enterRejudge() {
    _rejudgeEntries++;
  }

  /// Leaves a re-judge entry and runs a deferred teardown when it was the last one.
  void leaveRejudge() {
    if (_rejudgeEntries == 0) {
      throw StateError('The re-judge gate was released too many times.');
    }
    _rejudgeEntries--;
    if (_rejudgeEntries == 0 && _teardownRequested) {
      final action = _teardownAction;
      _teardownAction = null;
      action?.call();
    }
  }

  /// Runs [action] now, or after the in-flight re-judge entry leaves.
  void requestTeardown(void Function() action) {
    if (_rejudgeEntries > 0) {
      _teardownRequested = true;
      _teardownAction = action;
      return;
    }
    action();
  }

  /// Refuses later handler writes. A re-judge that has entered finishes first.
  void seal() {
    _sealed = true;
  }

  /// What a handler writes to [stream] is one frame (the contract of [DuplexStream.write]). A `PROBLEM` frame with a reserved
  /// `type` (OT-SES-412) is the frame of 500 `internal-error` instead (OT-SES-410); a `PROBLEM` that is not exactly one whole
  /// frame, and a frame that is followed by more bytes, cannot be judged and are refused with an [ArgumentError], so that no
  /// write can carry a reserved `type` past this check. Any other frame, also one that cannot be read here, is left as
  /// written.
  Uint8List _judged(Uint8List frame) {
    if (frame.isEmpty) {
      return frame;
    }
    final read = FrameCodec.tryRead(
      frame,
      transport,
      SessionLimits.messagePayload,
    );
    final whole = read.reason == FrameReason.none && read.frame != null;
    if (frame[0] == FrameType.problem.wire) {
      if (!whole || read.consumed != frame.length) {
        throw ArgumentError.value(
          frame,
          'frame',
          'a PROBLEM is written whole, as one frame of its own',
        );
      }
      final problem = readProblemMembers(codec, read.frame!.payload).value;
      if (problem != null && isReservedProblemType(problem.type)) {
        return FrameBytes.encodePayload(
          FrameType.problem,
          codec,
          (take) => ProtocolCodec.writeProblem(
            codec,
            ProblemCodes.internalError,
            take,
          ),
        );
      }
      return frame;
    }
    if (whole && read.consumed < frame.length) {
      throw ArgumentError.value(frame, 'frame', 'a write is one frame');
    }
    return frame;
  }

  Future<void> _writeFrame(Uint8List frame) => _write.run(() async {
    _throwIfNotWritable();
    await _inner.write(frame, abandon: cancellation);
  });

  Future<void> _writeTerminal(Problem problem, {Future<void>? abandon}) async {
    final bytes = FrameBytes.encodePayload(
      FrameType.problem,
      codec,
      (take) => ProtocolCodec.writeProblem(
        codec,
        isReservedProblemType(problem.type)
            ? ProblemCodes.internalError
            : problem,
        take,
      ),
    );
    await _inner.write(bytes, terminal: true, abandon: abandon);
    await _inner.finish();
    // The direction has ended: a reset that fails below does not make it writable again.
    _ended = true;
    // OT-SES-332: a `PROBLEM` before the client's `END` is followed by a reset with `cancel`.
    if (!_clientEnded && operation.shape != CallShape.clientChannel) {
      await _inner.reset(StreamResetCode.cancel);
    }
  }

  Future<void> _resetFromHandler(StreamResetCode code) => _write.run(() async {
    if (_abandoned || _ended || _endingOwned || _sealed || isCancelled) {
      return;
    }
    await _inner.reset(code);
  });

  Future<void> _abandonReset() async {
    _abandoned = true;
    await _inner.reset(StreamResetCode.internalError);
  }

  Future<_WaitKind> _waitFor(
    Future<void> handlerDone,
    Future<void> bound,
    Future<void> sessionEnded,
  ) async {
    final winner = await Future.any<Object?>([
      sessionEnded.then<Object?>((_) => const _SessionMark()),
      bound.then<Object?>((_) => const _BoundMark()),
      handlerDone.then<Object?>((_) => const _DoneMark()),
    ]);
    if (winner is _SessionMark) {
      return _WaitKind.session;
    }
    if (winner is _BoundMark) {
      return _WaitKind.bound;
    }
    return _WaitKind.done;
  }

  void _throwIfNotWritable() {
    if (_abandoned || _sealed || isCancelled || _ended) {
      throw const SessionCancelled();
    }
  }
}

final class _GatedStream implements DuplexStream {
  _GatedStream(this._owner, this._inner);

  final OperationCall _owner;
  final DuplexStream _inner;

  @override
  StreamResetCode? get peerReset => _inner.peerReset;

  @override
  StreamResetCode? get refusal => _inner.refusal;

  @override
  Future<StreamResetCode> get whenPeerReset => _inner.whenPeerReset;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    final judged = _owner._judged(frame);
    if (terminal) {
      return _owner._write.run(() async {
        _owner._throwIfNotWritable();
        await _inner.write(judged, terminal: true, abandon: abandon);
      });
    }
    return _owner._writeFrame(judged);
  }

  @override
  Future<Uint8List?> read() async {
    final raw = await _inner.read();
    // The client's direction ended with a frame that is exactly `END`, or with a FIN.
    if (raw == null) {
      if (_inner.peerReset == null && _inner.refusal == null) {
        _owner._clientEnded = true;
      }
    } else if (_owner._isEnd(raw)) {
      _owner._clientEnded = true;
    }
    return raw;
  }

  @override
  void cancelRead() => _inner.cancelRead();

  @override
  Future<void> finish() => _owner._write.run(() async {
    _owner._throwIfNotWritable();
    await _inner.finish();
    _owner._ended = true;
  });

  @override
  Future<void> reset(StreamResetCode code) => _owner._resetFromHandler(code);
}

final class _CallMutex {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() body) {
    final queued = _enqueue();
    return queued.previous.then((_) => body()).whenComplete(queued.release);
  }

  /// Waits until this caller owns the gate, or [until] or [sessionEnded] completes.
  Future<_Acquire> acquire({
    required Future<void> until,
    required Future<void> sessionEnded,
  }) async {
    final queued = _enqueue();
    final winner = await Future.any<Object?>([
      sessionEnded.then<Object?>((_) => const _SessionMark()),
      until.then<Object?>((_) => const _BoundMark()),
      queued.previous.then<Object?>((_) => const _HeldMark()),
    ]);
    if (winner is _HeldMark) {
      return _Held(queued.release);
    }
    unawaited(queued.previous.whenComplete(queued.release));
    if (winner is _SessionMark) {
      return const _SessionEnded();
    }
    return const _BoundExpired();
  }

  _Queued _enqueue() {
    final previous = _tail;
    final gate = Completer<void>();
    _tail = gate.future;
    return _Queued(previous, () {
      if (!gate.isCompleted) {
        gate.complete();
      }
    });
  }
}

final class _Queued {
  _Queued(this.previous, this.release);

  final Future<void> previous;
  final void Function() release;
}

sealed class _Acquire {
  const _Acquire();
}

final class _Held extends _Acquire {
  _Held(this.release);

  final void Function() release;
}

final class _BoundExpired extends _Acquire {
  const _BoundExpired();
}

final class _SessionEnded extends _Acquire {
  const _SessionEnded();
}

enum _WaitKind { done, bound, session }

final class _HeldMark {
  const _HeldMark();
}

final class _BoundMark {
  const _BoundMark();
}

final class _SessionMark {
  const _SessionMark();
}

final class _DoneMark {
  const _DoneMark();
}
