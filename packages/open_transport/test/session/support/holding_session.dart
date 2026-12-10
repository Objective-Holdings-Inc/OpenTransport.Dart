import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

/// A [DuplexSession] whose control stream does not finish the write of one frame type until
/// [release], as a peer that gives the control stream no flow-control credit: every other frame, read
/// and call goes to the wrapped session.
final class HoldingControlSession implements DuplexSession {
  /// Wraps the session the server would use and holds the writes of [held] frames.
  HoldingControlSession(this._inner, FrameType held)
    : _control = _HoldingStream(_inner.control, held, _inner.whenClosed);

  final DuplexSession _inner;
  final _HoldingStream _control;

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

  @override
  SessionTransportKind get transport => _inner.transport;

  @override
  SessionCodecKind get codec => _inner.codec;

  @override
  Future<DuplexStream> openStream() => _inner.openStream();

  @override
  Stream<DuplexStream> acceptStreams() => _inner.acceptStreams();

  @override
  Future<void> sendDatagram(Uint8List payload) => _inner.sendDatagram(payload);

  @override
  Stream<Uint8List> get datagrams => _inner.datagrams;

  @override
  Future<void> close(SessionCloseCode code) => _inner.close(code);

  @override
  SessionCloseCode? get closeCode => _inner.closeCode;

  @override
  Future<void> get whenClosed => _inner.whenClosed;

  @override
  void cancelPending() => _inner.cancelPending();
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
      // The write ends when the peer lets it, or when the session closes under it, which drops it.
      final ended = await Future.any<bool>([
        _gate.future.then((_) => false),
        _closed.then((_) => true),
      ]);
      if (ended) {
        return;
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
