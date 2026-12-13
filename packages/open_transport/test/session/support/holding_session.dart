import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'forwarding_session.dart';

/// A [DuplexSession] whose control stream does not finish the write of one frame type until
/// [release], as a peer that gives the control stream no flow-control credit: every other frame, read
/// and call goes to the wrapped session.
final class HoldingControlSession extends ForwardingDuplexSession {
  /// Wraps the session the server would use and holds the writes of `_held` frames.
  HoldingControlSession(super.inner, this._held);

  final FrameType _held;
  late final _HoldingStream _control = _HoldingStream(
    inner.control,
    _held,
    inner.whenClosed,
  );

  @override
  DuplexStream get control => _control;

  /// Completes when the write of the held frame has started and is waiting.
  Future<void> get entered => _control._entered.future;

  /// Lets the held write go on.
  void release() {
    if (!_control._gate.isCompleted) {
      _control._gate.complete();
    }
  }
}

final class _HoldingStream implements DuplexStream {
  _HoldingStream(this._inner, this._held, this._closed);

  final DuplexStream _inner;
  final FrameType _held;
  final Future<void> _closed;
  final Completer<void> _entered = Completer<void>();
  final Completer<void> _gate = Completer<void>();

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) async {
    if (frame[0] == _held.wire && !_entered.isCompleted) {
      _entered.complete();
      // As a transport does: the write ends when the peer lets it, or the caller abandons it, or the
      // session closes under it, which fails it.
      final ended = await Future.any<Object>([
        _gate.future.then<Object>((_) => const _Released()),
        _closed.then<Object>((_) => const _Closed()),
        ?abandon?.then<Object>((_) => const _Abandoned()),
      ]);
      if (ended is _Abandoned) {
        throw const SessionCancelled();
      }
      if (ended is _Closed) {
        throw StateError('The session is closed.');
      }
    }
    return _inner.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<Uint8List?> read() => _inner.read();

  @override
  void cancelRead() => _inner.cancelRead();

  @override
  Future<void> finish() => _inner.finish();

  @override
  Future<void> reset(StreamResetCode code) => _inner.reset(code);

  @override
  StreamResetCode? get peerReset => _inner.peerReset;
}

final class _Released {
  const _Released();
}

final class _Closed {
  const _Closed();
}

final class _Abandoned {
  const _Abandoned();
}
