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
  ///
  /// Terminal writes ([writeEnd], [writeProblem], and terminal frames written to [stream]) are bounded by
  /// `terminalWriteDeadline` on `clock` (OT-SES-944). `terminalWriteDeadline` must be greater than zero and at most
  /// [SessionLimits.terminalWriteDeadlineCeilingSeconds] seconds (30 seconds). When `onSessionEnd` invokes its registered
  /// callback or [sessionIsEnding] returns true, pending terminal writes stop without resetting the stream (OT-SES-241);
  /// `onSessionEnd` returns a detach callback that is invoked unconditionally once the bounded write finishes so no
  /// listener is retained on a long-lived session. When `terminalWriteDeadline` expires while the session is still open,
  /// the stream is reset `internal-error` and `onTerminalDeadlineReset` runs so the server releases the call's slot and
  /// channel state at the reset (OT-SES-951).
  OperationCall({
    required this.operation,
    required this.open,
    required this.principal,
    required DuplexStream stream,
    required this.codec,
    required this.transport,
    this._clock = const SystemSessionClock(),
    this._terminalWriteDeadline = const Duration(
      seconds: SessionLimits.terminalWriteDeadlineSeconds,
    ),
    this._onSessionEnd,
    bool Function()? sessionIsEnding,
    this._onTerminalDeadlineReset,
  }) : _inner = stream,
       _sessionIsEnding = sessionIsEnding ?? _neverEnding {
    if (_terminalWriteDeadline <= Duration.zero ||
        _terminalWriteDeadline >
            const Duration(
              seconds: SessionLimits.terminalWriteDeadlineCeilingSeconds,
            )) {
      throw ArgumentError.value(
        _terminalWriteDeadline,
        'terminalWriteDeadline',
        'terminalWriteDeadline is greater than zero and at most 30 seconds (OT-SES-944).',
      );
    }
  }

  static bool _neverEnding() => false;

  /// The catalog descriptor.
  final OperationDescriptor operation;

  /// The `OPEN`.
  final Open open;

  /// The principal at `OPEN` time, or null when the operation's effective `security.roles` is
  /// `null` and the session has none (OT-CAT-120, OT-SES-226). A unary or client-stream call keeps
  /// this across a refresh (OT-SES-253).
  final SessionPrincipal? principal;

  /// The stream. Writes, finish and reset go through this call's gate. A terminal `PROBLEM` is written with
  /// [writeProblem], which also follows it with the reset of OT-SES-332 when the client's `END` was not read.
  late final DuplexStream stream = _GatedStream(this, _inner);

  /// The session codec.
  final SessionCodecKind codec;

  /// The session transport.
  final SessionTransportKind transport;

  final DuplexStream _inner;
  final SessionClock _clock;
  final Duration _terminalWriteDeadline;
  final void Function() Function(void Function())? _onSessionEnd;
  final bool Function() _sessionIsEnding;
  final void Function()? _onTerminalDeadlineReset;
  final _write = _CallMutex();
  final Completer<void> _cancelled = Completer<void>();
  final Set<void Function()> _onCancel = <void Function()>{};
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

  /// Whether this call has ended with a terminal frame or been abandoned (OT-SES-501).
  bool get isEnded => _ended || _abandoned;

  /// Completes when [isCancelled] becomes true.
  Future<void> get cancellation => _cancelled.future;

  static void _noop() {}

  void Function() _addCancelListener(void Function() listener) {
    if (isCancelled) {
      listener();
      return _noop;
    }
    _onCancel.add(listener);
    return () => _onCancel.remove(listener);
  }

  /// Cancels the handler so it stops writing; does not write a terminal frame.
  void cancel() {
    if (!_cancelled.isCompleted) {
      _cancelled.complete();
      final listeners = List<void Function()>.of(_onCancel);
      _onCancel.clear();
      for (final listener in listeners) {
        listener();
      }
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
  Future<void> writeEnd() => _runTerminalWrite((abandon) async {
    await _inner.write(FrameBytes.encode(SessionFrame.end), abandon: abandon);
    await _inner.finish();
    _ended = true;
  });

  /// Writes a terminal `PROBLEM` and finishes this direction.
  ///
  /// A [problem] whose `type` is one of the two that a client reserves for the problems it builds itself (OT-SES-412) is
  /// answered with 500 `internal-error` instead (OT-SES-410), here, in [endWithProblem] and in a `PROBLEM` frame written to
  /// [stream]: a client refuses a reserved `type` whatever the rest of the problem says, and the server's application is not
  /// trusted to know that.
  Future<void> writeProblem(Problem problem) =>
      _runTerminalWrite((abandon) => _writeTerminal(problem, abandon: abandon));

  /// Cancels the call, then writes one terminal [problem] on the write gate.
  ///
  /// The in-flight write is cancelled first. The gate, [handlerDone], and the
  /// terminal `PROBLEM` write then share one [deadline] on [clock] (OT-SES-259),
  /// together with an optional external [expired] future (such as a client
  /// channel's monotonic deadline timer). When [deadline] is zero or negative,
  /// the stream is reset `internal-error` immediately without writing a
  /// `PROBLEM`. If the bound expires, the stream is reset `internal-error` and
  /// marked abandoned, and no `PROBLEM` is written. [sessionIsEnding],
  /// [onSessionEnd] (which defaults to the call's own registration callback
  /// when [sessionEnded] is omitted), or [sessionEnded] abandons the wait
  /// without that reset. [requestTeardown] does not seal the gate while this
  /// entry is in flight.
  Future<void> endWithProblem(
    Problem problem, {
    required SessionClock clock,
    required Duration deadline,
    required bool Function() sessionIsEnding,
    required Future<void> handlerDone,
    Future<void>? sessionEnded,
    void Function() Function(void Function())? onSessionEnd,
    Future<void>? expired,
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
      if (deadline <= Duration.zero) {
        await _abandonReset();
        return;
      }
      final bound = Completer<void>();
      final ended = Completer<void>();
      final stop = Completer<void>();
      var finished = false;
      SessionTimer? timer;
      void Function()? detachSession;
      void completeEnded() {
        if (finished || ended.isCompleted) {
          return;
        }
        timer?.cancel();
        ended.complete();
        if (!stop.isCompleted) {
          stop.complete();
        }
      }

      void completeBound() {
        if (finished || bound.isCompleted) {
          return;
        }
        if (sessionIsEnding() || ended.isCompleted) {
          completeEnded();
          return;
        }
        bound.complete();
        if (!stop.isCompleted) {
          stop.complete();
        }
      }

      _Held? held;
      try {
        final register =
            onSessionEnd ?? (sessionEnded == null ? _onSessionEnd : null);
        if (register != null) {
          detachSession = register(completeEnded);
        }
        if (sessionEnded != null) {
          unawaited(
            sessionEnded.then<void>(
              (_) => completeEnded(),
              onError: (Object _, StackTrace _) {},
            ),
          );
        }
        if (ended.isCompleted || sessionIsEnding()) {
          return;
        }
        if (expired != null) {
          unawaited(
            expired.then<void>(
              (_) => completeBound(),
              onError: (Object _, StackTrace _) {},
            ),
          );
        }
        timer = clock.schedule(deadline, completeBound);
        final acquired = await _write.acquire(until: stop.future);
        if (acquired is! _Held || ended.isCompleted || sessionIsEnding()) {
          if (acquired is _Held) {
            acquired.release();
          }
          if (bound.isCompleted && !ended.isCompleted && !sessionIsEnding()) {
            await _abandonReset();
          }
          return;
        }
        acquired.release();
        if (bound.isCompleted) {
          await _abandonReset();
          return;
        }
        final wait = await _waitFor(handlerDone, bound.future, ended.future);
        if (wait == _WaitKind.session ||
            ended.isCompleted ||
            sessionIsEnding()) {
          return;
        }
        if (wait == _WaitKind.bound || bound.isCompleted) {
          await _abandonReset();
          return;
        }
        if (_ended || _abandoned) {
          return;
        }
        final writeHeld = await _write.acquire(until: stop.future);
        if (writeHeld is! _Held || ended.isCompleted || sessionIsEnding()) {
          if (writeHeld is _Held) {
            writeHeld.release();
          }
          if (bound.isCompleted && !ended.isCompleted && !sessionIsEnding()) {
            await _abandonReset();
          }
          return;
        }
        held = writeHeld;
        if (_ended || _abandoned || _sealed) {
          return;
        }
        if (bound.isCompleted) {
          await _abandonReset();
          return;
        }
        try {
          await _writeTerminal(problem, abandon: stop.future);
          _ended = true;
        } on SessionCancelled {
          if (bound.isCompleted &&
              !ended.isCompleted &&
              !sessionIsEnding() &&
              !_abandoned &&
              !_ended) {
            await _abandonReset();
          }
        }
      } finally {
        finished = true;
        detachSession?.call();
        timer?.cancel();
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

  Future<void> _writeFrame(Uint8List frame, {Future<void>? abandon}) async {
    _throwIfNotWritable();
    if (abandon == null || identical(abandon, cancellation)) {
      _Held? held;
      void Function()? detachCancel;
      try {
        final cancelled = Completer<void>();
        detachCancel = _addCancelListener(() {
          if (!cancelled.isCompleted) {
            cancelled.complete();
          }
        });
        if (cancelled.isCompleted) {
          throw const SessionCancelled();
        }
        final acquired = await _write.acquire(until: cancelled.future);
        if (acquired is! _Held) {
          throw const SessionCancelled();
        }
        held = acquired;
        _throwIfNotWritable();
        await _inner.write(frame, abandon: cancelled.future);
      } finally {
        detachCancel?.call();
        held?.release();
      }
      return;
    }
    final stop = Completer<void>();
    stop.future.ignore();
    Object? callerError;
    StackTrace? callerStack;
    var finished = false;
    void completeStop() {
      if (!finished && !stop.isCompleted) {
        stop.complete();
      }
    }

    void Function()? detachCancel;
    _Held? held;
    try {
      detachCancel = _addCancelListener(completeStop);
      unawaited(
        abandon.then<void>(
          (_) => completeStop(),
          onError: (Object error, StackTrace stackTrace) {
            if (finished || stop.isCompleted) {
              return;
            }
            callerError ??= error;
            callerStack ??= stackTrace;
            stop.completeError(error, stackTrace);
          },
        ),
      );
      if (stop.isCompleted) {
        throw const SessionCancelled();
      }
      final acquired = await _write.acquire(until: stop.future);
      if (acquired is! _Held) {
        final error = callerError;
        if (error != null) {
          Error.throwWithStackTrace(error, callerStack!);
        }
        throw const SessionCancelled();
      }
      held = acquired;
      _throwIfNotWritable();
      final error = callerError;
      if (error != null) {
        Error.throwWithStackTrace(error, callerStack!);
      }
      if (stop.isCompleted) {
        throw const SessionCancelled();
      }
      await _inner.write(frame, abandon: stop.future);
    } finally {
      finished = true;
      detachCancel?.call();
      held?.release();
    }
  }

  /// Bounds one terminal write by `_terminalWriteDeadline` on `_clock`, starting before `_write` mutex acquisition
  /// (OT-SES-944). Synchronous state (`_sessionIsEnding`, `isCancelled`) and a single-completion `cause` decide whether a
  /// cancellation was caused by the deadline; only the deadline resets the stream `internal-error`.
  Future<void> _runTerminalWrite(
    Future<void> Function(Future<void> abandon) body, {
    Future<void>? abandon,
  }) async {
    _throwIfNotWritable();
    if (_sessionIsEnding()) {
      throw const SessionCancelled();
    }
    final stop = Completer<void>();
    stop.future.ignore();
    var cause = _StopCause.none;
    Object? callerError;
    StackTrace? callerStack;
    var finished = false;
    SessionTimer? timer;
    void completeStop(_StopCause reason) {
      if (finished || cause != _StopCause.none) {
        return;
      }
      cause = reason;
      timer?.cancel();
      if (!stop.isCompleted) {
        stop.complete();
      }
    }

    void Function()? detachCancel;
    void Function()? detachSession;
    _Held? held;
    try {
      detachCancel = _addCancelListener(
        () => completeStop(_StopCause.cancelled),
      );
      if (abandon != null && !identical(abandon, cancellation)) {
        unawaited(
          abandon.then<void>(
            (_) => completeStop(_StopCause.caller),
            onError: (Object error, StackTrace stackTrace) {
              if (finished || cause != _StopCause.none) {
                return;
              }
              cause = _StopCause.caller;
              callerError = error;
              callerStack = stackTrace;
              timer?.cancel();
              if (!stop.isCompleted) {
                stop.completeError(error, stackTrace);
              }
            },
          ),
        );
      }
      if (stop.isCompleted) {
        throw const SessionCancelled();
      }
      detachSession = _onSessionEnd?.call(
        () => completeStop(_StopCause.session),
      );
      if (stop.isCompleted || _sessionIsEnding()) {
        throw const SessionCancelled();
      }
      timer = _clock.schedule(_terminalWriteDeadline, () {
        if (finished) {
          return;
        }
        if (_sessionIsEnding()) {
          completeStop(_StopCause.session);
          return;
        }
        if (isCancelled) {
          completeStop(_StopCause.cancelled);
          return;
        }
        completeStop(_StopCause.deadline);
      });
      final acquired = await _write.acquire(until: stop.future);
      if (acquired is! _Held) {
        if (cause == _StopCause.deadline &&
            !_sessionIsEnding() &&
            !isCancelled) {
          await _abandonReset();
        }
        throw const SessionCancelled();
      }
      held = acquired;
      _throwIfNotWritable();
      if (_sessionIsEnding()) {
        throw const SessionCancelled();
      }
      final error = callerError;
      if (error != null) {
        Error.throwWithStackTrace(error, callerStack!);
      }
      if (cause != _StopCause.none) {
        if (cause == _StopCause.deadline) {
          await _abandonReset();
        }
        throw const SessionCancelled();
      }
      try {
        await body(stop.future);
      } on SessionCancelled {
        if (cause == _StopCause.deadline &&
            !_sessionIsEnding() &&
            !isCancelled &&
            !_ended) {
          await _abandonReset();
        }
        rethrow;
      }
    } finally {
      finished = true;
      detachCancel?.call();
      detachSession?.call();
      timer?.cancel();
      held?.release();
    }
  }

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
    if (_abandoned || _ended) {
      return;
    }
    // Marked and cancelled synchronously before awaiting reset so in-flight writes abandon with SessionCancelled and no write
    // or finish can slip in during teardown (OT-SES-501).
    _abandoned = true;
    cancel();
    try {
      await _inner.reset(StreamResetCode.internalError);
    } on StateError {
      // The transport closed the stream first.
    } on SessionCancelled {
      // The session is closing.
    } finally {
      cancel();
      _onTerminalDeadlineReset?.call();
    }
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
    final isTerminal =
        terminal ||
        (judged.isNotEmpty &&
            (judged[0] == FrameType.end.wire ||
                judged[0] == FrameType.problem.wire));
    if (isTerminal) {
      return _owner._runTerminalWrite(
        (stop) => _inner.write(judged, terminal: terminal, abandon: stop),
        abandon: abandon,
      );
    }
    return _owner._writeFrame(judged, abandon: abandon);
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
  Future<void> finish() async {
    _owner._throwIfNotWritable();
    await _owner._write.run(() async {
      _owner._throwIfNotWritable();
      await _inner.finish();
      _owner._ended = true;
    });
  }

  @override
  Future<void> reset(StreamResetCode code) => _owner._resetFromHandler(code);
}

final class _CallMutex {
  Future<void> _tail = Future<void>.value();
  int _pending = 0;

  Future<T> run<T>(Future<T> Function() body) {
    final queued = _enqueue();
    return queued.previous.then((_) => body()).whenComplete(queued.release);
  }

  /// Waits until this caller owns the gate, or [until] completes.
  Future<_Acquire> acquire({required Future<void> until}) async {
    if (_pending == 0) {
      return _Held(_enqueue().release);
    }
    final queued = _enqueue();
    final Object? winner;
    try {
      winner = await Future.any<Object?>([
        until.then<Object?>((_) => const _BoundMark()),
        queued.previous.then<Object?>((_) => const _HeldMark()),
      ]);
    } on Object {
      unawaited(queued.previous.whenComplete(queued.release));
      rethrow;
    }
    if (winner is _HeldMark) {
      return _Held(queued.release);
    }
    unawaited(queued.previous.whenComplete(queued.release));
    return const _BoundExpired();
  }

  _Queued _enqueue() {
    _pending++;
    final previous = _tail;
    final gate = Completer<void>();
    _tail = gate.future;
    var released = false;
    return _Queued(previous, () {
      if (released) {
        return;
      }
      released = true;
      _pending--;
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

enum _WaitKind { done, bound, session }

enum _StopCause { none, deadline, cancelled, session, caller }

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
