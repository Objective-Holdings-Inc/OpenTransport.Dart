import 'dart:typed_data';

import 'package:open_transport/session.dart';

/// A [DuplexSession] that records, per operation stream it opens, the frame types written and each
/// `finish`, in order: `OPEN`, `END`, `finish` (OT-SES-330).
final class RecordingSession implements DuplexSession {
  /// Wraps the session the client would use.
  RecordingSession(this._inner);

  final DuplexSession _inner;

  /// One event list per stream from [openStream], in opening order.
  final List<List<String>> streams = [];

  @override
  SessionTransportKind get transport => _inner.transport;

  @override
  SessionCodecKind get codec => _inner.codec;

  @override
  DuplexStream get control => _inner.control;

  @override
  Future<DuplexStream> openStream() async {
    final events = <String>[];
    streams.add(events);
    return _RecordingStream(await _inner.openStream(), events);
  }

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

final class _RecordingStream implements DuplexStream {
  _RecordingStream(this._inner, this._events);

  final DuplexStream _inner;
  final List<String> _events;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    _events.add(FrameType.values.firstWhere((t) => t.wire == frame[0]).name);
    return _inner.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<Uint8List?> read() => _inner.read();

  @override
  void cancelRead() => _inner.cancelRead();

  @override
  Future<void> finish() {
    _events.add('finish');
    return _inner.finish();
  }

  @override
  Future<void> reset(StreamResetCode code) {
    _events.add('reset');
    return _inner.reset(code);
  }

  @override
  StreamResetCode? get peerReset => _inner.peerReset;
}
