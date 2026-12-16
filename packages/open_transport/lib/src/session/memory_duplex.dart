import 'dart:async';
import 'dart:typed_data';

import 'duplex.dart';
import 'lost_connection.dart';
import 'session_cancelled.dart';
import 'session_close_code.dart';
import 'session_codec_kind.dart';
import 'session_limits.dart';
import 'session_transport_kind.dart';
import 'stream_reset_code.dart';

/// A pair of in-memory duplex sessions for tests: each side's writes are the other side's reads.
final class MemoryDuplexPair {
  /// Builds a connected pair.
  MemoryDuplexPair({
    this.transport = SessionTransportKind.webTransport,
    this.codec = SessionCodecKind.messagePack,
  }) {
    final clientControl = _MemoryStream();
    final serverControl = _MemoryStream();
    clientControl.pair(serverControl);
    serverControl.pair(clientControl);
    final clientIncoming = _BoundedQueue<DuplexStream>(
      SessionLimits.operationStreams + 2,
    );
    final serverIncoming = _BoundedQueue<DuplexStream>(
      SessionLimits.operationStreams + 2,
    );
    final client = _MemorySession(
      transport,
      codec,
      clientControl,
      serverIncoming,
      clientIncoming,
    );
    final server = _MemorySession(
      transport,
      codec,
      serverControl,
      clientIncoming,
      serverIncoming,
    );
    client.peer = server;
    server.peer = client;
    this.client = client;
    this.server = server;
  }

  /// The session transport.
  final SessionTransportKind transport;

  /// The session codec.
  final SessionCodecKind codec;

  /// The client side.
  late final DuplexSession client;

  /// The server side.
  late final DuplexSession server;

  /// How many data frames one direction queues before [DuplexStream.write] waits.
  ///
  /// A terminal frame may use one further slot, so a `PROBLEM` is not stuck behind
  /// a peer that has stopped reading (OT-SES-351, section 14).
  static const int streamFrameCapacity = 32;
}

final class _MemorySession implements DuplexSession, LostConnection {
  _MemorySession(
    this.transport,
    this.codec,
    this.control,
    this._incoming,
    this._peerIncoming,
  );

  @override
  final SessionTransportKind transport;

  @override
  final SessionCodecKind codec;

  @override
  final DuplexStream control;

  final _BoundedQueue<DuplexStream> _incoming;
  final _BoundedQueue<DuplexStream> _peerIncoming;
  final _closed = Completer<void>();
  // The operation streams of this side, so a lost connection can end their reads (a transport that is gone ends them).
  final List<WeakReference<DuplexStream>> _streams = [];
  final _datagramController = StreamController<Uint8List>.broadcast();
  SessionCloseCode? _closeCode;
  _MemorySession? peer;

  @override
  SessionCloseCode? get closeCode => _closeCode;

  @override
  Future<void> get whenClosed => _closed.future;

  @override
  Stream<Uint8List> get datagrams => _datagramController.stream;

  @override
  Future<DuplexStream> openStream() async {
    final local = _MemoryStream();
    final remote = _MemoryStream();
    local.pair(remote);
    remote.pair(local);
    _track(local);
    peer?._track(remote);
    await _peerIncoming.add(remote);
    return local;
  }

  @override
  Stream<DuplexStream> acceptStreams() async* {
    while (true) {
      final stream = await _incoming.take();
      if (stream == null) {
        return;
      }
      yield stream;
    }
  }

  @override
  Future<void> sendDatagram(Uint8List payload) async {
    peer?._receiveDatagram(payload);
  }

  @override
  Future<void> close(SessionCloseCode code) async {
    _closeCode ??= code;
    if (!_closed.isCompleted) {
      _closed.complete();
    }
    _incoming.close();
    _peerIncoming.close();
    control.cancelRead();
    final other = peer;
    if (other != null) {
      other._observePeerClose(code);
    }
    await control.finish();
  }

  @override
  void cancelPending() {
    _incoming.close();
    control.cancelRead();
  }

  @override
  void loseConnection() {
    if (_closeCode != null) {
      return;
    }
    // No close code is written: the peer's transport sees the connection end, which it reports as going-away, and the reads of
    // the streams on both sides end, as they do when a connection is gone.
    _observePeerClose(SessionCloseCode.goingAway);
    peer?._observePeerClose(SessionCloseCode.goingAway);
    _endReads();
    peer?._endReads();
  }

  /// Remembers [stream], weakly: a stream that nothing holds any more is no stream whose read is pending.
  void _track(DuplexStream stream) {
    _streams
      ..removeWhere((weak) => weak.target == null)
      ..add(WeakReference(stream));
  }

  void _endReads() {
    for (final weak in _streams) {
      weak.target?.cancelRead();
    }
  }

  void _observePeerClose(SessionCloseCode code) {
    _closeCode ??= code;
    if (!_closed.isCompleted) {
      _closed.complete();
    }
    _incoming.close();
    control.cancelRead();
  }

  void _receiveDatagram(Uint8List payload) {
    if (!_datagramController.isClosed) {
      _datagramController.add(payload);
    }
  }
}

final class _MemoryStream implements DuplexStream {
  final _inbound = _BoundedQueue<Uint8List>(
    MemoryDuplexPair.streamFrameCapacity,
  );
  _MemoryStream? _peer;
  StreamResetCode? _peerReset;
  final Completer<StreamResetCode> _peerResetSignal =
      Completer<StreamResetCode>();

  void pair(_MemoryStream peer) => _peer = peer;

  @override
  StreamResetCode? get peerReset => _peerReset;

  @override
  StreamResetCode? get refusal => null;

  @override
  Future<StreamResetCode> get whenPeerReset => _peerResetSignal.future;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) async {
    final peer = _peer;
    if (peer == null) {
      throw StateError('The stream is not paired.');
    }
    try {
      await peer._inbound.add(
        Uint8List.fromList(frame),
        terminal: terminal,
        abandon: abandon,
      );
    } on SessionCancelled {
      rethrow;
    } on StateError {
      if (_peerReset == null) {
        rethrow;
      }
    }
  }

  @override
  Future<Uint8List?> read() => _inbound.take();

  @override
  void cancelRead() => _inbound.close();

  /// Finishes this direction only: the peer reads null after the queued frames. This side's own
  /// reads go on until the peer finishes or a side resets.
  @override
  Future<void> finish() async {
    _peer?._inbound.close();
  }

  @override
  Future<void> reset(StreamResetCode code) async {
    final peer = _peer;
    if (peer != null) {
      peer._peerReset = code;
      if (!peer._peerResetSignal.isCompleted) {
        peer._peerResetSignal.complete(code);
      }
      peer._inbound.close();
    }
    _inbound.close();
  }
}

final class _BoundedQueue<T> {
  _BoundedQueue(this._capacity);

  final int _capacity;
  final List<T> _items = [];
  final List<Completer<void>> _space = [];
  Completer<void>? _data;
  bool _closed = false;

  Future<void> add(
    T item, {
    bool terminal = false,
    Future<void>? abandon,
  }) async {
    final limit = terminal ? _capacity + 1 : _capacity;
    while (_items.length >= limit && !_closed) {
      final wait = Completer<void>();
      _space.add(wait);
      final pending = <Future<Object?>>[
        wait.future.then<Object?>((_) => const _SpaceReady()),
      ];
      if (abandon != null) {
        pending.add(abandon.then<Object?>((_) => const _WriteAbandoned()));
      }
      final Object? winner;
      try {
        winner = await Future.any<Object?>(pending);
      } finally {
        _space.remove(wait);
      }
      if (winner is _WriteAbandoned) {
        throw const SessionCancelled();
      }
    }
    if (_closed) {
      throw StateError('The queue is closed.');
    }
    _items.add(item);
    final waiter = _data;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }

  Future<T?> take() async {
    while (_items.isEmpty && !_closed) {
      final wait = Completer<void>();
      _data = wait;
      await wait.future;
    }
    if (_items.isEmpty) {
      return null;
    }
    final item = _items.removeAt(0);
    if (_space.isNotEmpty) {
      _space.removeAt(0).complete();
    }
    return item;
  }

  void close() {
    _closed = true;
    final waiter = _data;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
    for (final wait in _space) {
      if (!wait.isCompleted) {
        wait.complete();
      }
    }
    _space.clear();
  }
}

final class _SpaceReady {
  const _SpaceReady();
}

final class _WriteAbandoned {
  const _WriteAbandoned();
}
