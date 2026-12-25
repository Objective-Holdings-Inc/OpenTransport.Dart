import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'browser_transport.dart';
import 'close_map.dart';
import 'lifetime.dart';

/// Opens a [DuplexSession] through [open].
///
/// [url] must be an `https` URL with a host and no userinfo, query, fragment,
/// or port 0; invalid URLs are refused with [ArgumentError] before [open] is
/// used. The control stream is the first [BrowserTransport.createBidirectionalStream]
/// after `ready`. [idleTimeout] and [keepAliveInterval] are refused unless they
/// are whole milliseconds inside OT-SES-021, before [open] is used. The browser
/// cannot apply them; the server keep-alive of OT-SES-021 keeps the path.
Future<DuplexSession> openBrowserSession({
  required Uri url,
  required SessionCodecKind codec,
  required BrowserTransportFactory open,
  BrowserLifetime lifetime = const NoBrowserLifetime(),
  List<Uint8List> serverCertificateHashes = const [],
  Duration idleTimeout = const Duration(
    seconds: SessionLimits.idleTimeoutSeconds,
  ),
  Duration keepAliveInterval = const Duration(
    seconds: SessionLimits.keepAliveIntervalSeconds,
  ),
  Duration connectTimeout = const Duration(seconds: 15),
}) async {
  _checkUrl(url);
  _millis(
    idleTimeout,
    'idleTimeout',
    SessionLimits.idleTimeoutFloorSeconds * 1000,
    SessionLimits.maximumCredentialLifetimeHours * 3600 * 1000,
  );
  _millis(
    keepAliveInterval,
    'keepAliveInterval',
    SessionLimits.keepAliveIntervalMinimumSeconds * 1000,
    SessionLimits.keepAliveIntervalMaximumSeconds * 1000,
  );
  _hashes(serverCertificateHashes);
  final offered = ProtocolTokens.of(codec);
  final pending = open(
    url: url,
    serverCertificateHashes: serverCertificateHashes,
    protocols: [offered],
  );
  final BrowserTransport transport;
  try {
    transport = await pending.timeout(connectTimeout);
  } on TimeoutException {
    unawaited(
      pending.then((late) {
        late.close(closeCode: 0, reason: '');
      }),
    );
    throw BrowserConnectException('the browser connect timed out: $url');
  }
  try {
    await transport.ready.timeout(connectTimeout);
  } on TimeoutException {
    transport.close(closeCode: 0, reason: '');
    throw BrowserConnectException('the browser connect timed out: $url');
  } on Object {
    transport.close(closeCode: 0, reason: '');
    rethrow;
  }
  final answered = transport.protocol;
  if (answered != offered) {
    transport.close(
      closeCode: SessionCloseCode.protocolViolation.wire,
      reason: SessionCloseCode.protocolViolation.reason,
    );
    throw const BrowserConnectException(
      "the server's protocol is not one the client offered (OT-SES-010)",
    );
  }
  final BrowserBidiStream control;
  try {
    control = await transport.createBidirectionalStream().timeout(
      connectTimeout,
    );
  } on TimeoutException {
    transport.close(closeCode: 0, reason: '');
    throw BrowserConnectException('the control stream open timed out: $url');
  } on Object {
    transport.close(closeCode: 0, reason: '');
    rethrow;
  }
  return _BrowserSession(
    transport: transport,
    lifetime: lifetime,
    codec: codec,
    controlStream: control,
  );
}

/// The browser connect failed, or the peer refused it.
final class BrowserConnectException implements Exception {
  /// A failed connect with [message].
  const BrowserConnectException(this.message);

  /// The failure text.
  final String message;

  @override
  String toString() => 'BrowserConnectException: $message';
}

void _checkUrl(Uri url) {
  if (url.scheme != 'https') {
    throw ArgumentError.value(url, 'url', 'WebTransport requires an https URL');
  }
  if (url.host.isEmpty) {
    throw ArgumentError.value(url, 'url', 'a WebTransport URL has no host');
  }
  if (url.userInfo.isNotEmpty) {
    throw ArgumentError.value(
      url,
      'url',
      'a WebTransport URL must not carry userinfo',
    );
  }
  if (url.hasQuery) {
    throw ArgumentError.value(
      url,
      'url',
      'a WebTransport URL must not carry a query',
    );
  }
  if (url.hasFragment) {
    throw ArgumentError.value(
      url,
      'url',
      'a WebTransport URL must not carry a fragment',
    );
  }
  if (url.hasPort && url.port == 0) {
    throw ArgumentError.value(
      url,
      'url',
      'a WebTransport URL must not use port 0',
    );
  }
}

int _millis(Duration value, String name, int minMs, int maxMs) {
  final micros = value.inMicroseconds;
  if (micros % Duration.microsecondsPerMillisecond != 0) {
    throw ArgumentError.value(
      value,
      name,
      '$name must be a whole number of milliseconds',
    );
  }
  final ms = micros ~/ Duration.microsecondsPerMillisecond;
  if (ms < minMs || ms > maxMs) {
    throw ArgumentError.value(value, name, '$name is outside OT-SES-021');
  }
  return ms;
}

void _hashes(List<Uint8List> hashes) {
  for (final hash in hashes) {
    if (hash.length != 32) {
      throw ArgumentError.value(
        hash.length,
        'serverCertificateHashes',
        'each hash is 32 bytes',
      );
    }
  }
}

final class _BrowserSession implements DuplexSession, LostConnection {
  _BrowserSession({
    required this._transport,
    required this._lifetime,
    required this.codec,
    required BrowserBidiStream controlStream,
  }) {
    _control = _BrowserStream(this, controlStream, control: true);
    _lifetime.bind(this, _transport);
    final weak = WeakReference(this);
    unawaited(_watchClosed(weak, _transport));
    unawaited(_watchForbidden(weak, _transport.incomingBidirectional));
    unawaited(_watchForbidden(weak, _transport.incomingUnidirectional));
    unawaited(_watchForbidden(weak, _transport.incomingDatagrams));
  }

  final BrowserTransport _transport;
  final BrowserLifetime _lifetime;
  final Completer<void> _done = Completer<void>();
  final List<WeakReference<_BrowserStream>> _opened = [];

  @override
  final SessionCodecKind codec;

  late final _BrowserStream _control;
  SessionCloseCode? _closeCode;
  var _sent = false;

  @override
  SessionTransportKind get transport => SessionTransportKind.webTransport;

  @override
  DuplexStream get control => _control;

  @override
  SessionCloseCode? get closeCode => _closeCode;

  @override
  Future<void> get whenClosed => _done.future;

  @override
  Stream<Uint8List> get datagrams => const Stream<Uint8List>.empty();

  @override
  Stream<DuplexStream> acceptStreams() => const Stream<DuplexStream>.empty();

  @override
  Future<DuplexStream> openStream() async {
    if (_closeCode != null || _sent) {
      throw StateError('The session is closed.');
    }
    final opened = await _transport.createBidirectionalStream();
    if (_closeCode != null || _sent) {
      // The stream of a session that closed meanwhile is ended on both sides; a failure of that reaches the caller.
      await _endBothSides(opened, StreamResetCode.refused.wire);
      throw StateError('The session is closed.');
    }
    final stream = _BrowserStream(this, opened, control: false);
    _opened.removeWhere((weak) => weak.target == null);
    _opened.add(WeakReference(stream));
    return stream;
  }

  @override
  Future<void> sendDatagram(Uint8List payload) async {
    if (_sent) {
      return;
    }
    await beginClose(SessionCloseCode.protocolViolation);
  }

  @override
  Future<void> close(SessionCloseCode code) => beginClose(code);

  @override
  void cancelPending() {
    _control.cancelRead();
    for (final weak in _opened) {
      weak.target?.cancelRead();
    }
  }

  /// Sets [code] when none is set, completes [whenClosed], and closes the
  /// browser transport. The returned future ends when the streams are torn down; it fails with every failure of that
  /// which is not the transport having ended a stream (a caller of [close] gets it, and the session is closed all the
  /// same).
  Future<void> beginClose(SessionCloseCode code) {
    final send = _closeCode ?? code;
    return _close(code, send.wire, send.reason);
  }

  /// Ends the session as a lost connection (OT-SES-264): the browser transport is closed with code 0 and no reason, which
  /// the peer reads as `going-away` and which writes no session close code, and this side reports `going-away`.
  @override
  void loseConnection() {
    if (_closeCode != null) {
      return;
    }
    // The teardown of the streams has no caller to tell: a failure of it is the zone's, loud, as that of a close that the
    // session starts by itself (issue 118).
    unawaited(_close(SessionCloseCode.goingAway, 0, ''));
  }

  Future<void> _close(SessionCloseCode code, int wire, String reason) {
    _observe(code);
    if (_sent) {
      return Future<void>.value();
    }
    _sent = true;
    _lifetime.release(this);
    final teardowns = <Future<void>>[
      _control.tearDown(),
      for (final weak in _opened)
        weak.target?.tearDown() ?? Future<void>.value(),
    ];
    _transport.close(closeCode: wire, reason: reason);
    return _waitForAll(teardowns);
  }

  void _observe(SessionCloseCode code) {
    _closeCode ??= code;
    cancelPending();
    if (!_done.isCompleted) {
      _done.complete();
    }
  }
}

Future<void> _watchClosed(
  WeakReference<_BrowserSession> weak,
  BrowserTransport transport,
) async {
  final BrowserCloseInfo info;
  try {
    info = await transport.closed;
  } on Object {
    weak.target?._observe(SessionCloseCode.goingAway);
    return;
  }
  final session = weak.target;
  if (session == null || session._sent) {
    return;
  }
  session._observe(mapBrowserClose(info));
}

Future<void> _watchForbidden(
  WeakReference<_BrowserSession> weak,
  Stream<void> incoming,
) async {
  try {
    await for (final _ in incoming) {
      final session = weak.target;
      if (session == null || session._sent) {
        return;
      }
      unawaited(session.beginClose(SessionCloseCode.protocolViolation));
      return;
    }
  } on Object {
    // The transport already ended.
  }
}

final class _BrowserStream implements DuplexStream {
  _BrowserStream(this._session, this._stream, {required this._control});

  final _BrowserSession _session;
  final BrowserBidiStream _stream;
  final bool _control;
  final _Buffer _buffer = _Buffer();
  final int _cap = SessionLimits.frameCeiling + 9;

  Completer<Uint8List?>? _waiter;
  Completer<void>? _tail;
  StreamResetCode? _peerReset;
  StreamResetCode? _refusal;
  final Completer<StreamResetCode> _peerResetSignal =
      Completer<StreamResetCode>();
  var _pumping = false;
  var _ended = false;
  var _torn = false;

  @override
  StreamResetCode? get peerReset => _peerReset;

  @override
  StreamResetCode? get refusal => _refusal;

  @override
  Future<StreamResetCode> get whenPeerReset => _peerResetSignal.future;

  void _notePeerReset(StreamResetCode code) {
    // The first reset of the peer is the one that `peerReset` and `whenPeerReset` both report.
    _peerReset ??= code;
    if (!_peerResetSignal.isCompleted) {
      _peerResetSignal.complete(code);
    }
  }

  /// Cancels the reader. Session close uses this so a leftover reader does not
  /// outlive the browser transport.
  Future<void> tearDown() async {
    if (_torn) {
      return;
    }
    _torn = true;
    await _stream.cancelReader();
  }

  @override
  Future<Uint8List?> read() {
    if (_waiter != null) {
      throw StateError('a read is already in progress');
    }
    final waiter = Completer<Uint8List?>();
    _waiter = waiter;
    _schedule();
    return waiter.future;
  }

  @override
  void cancelRead() {
    final waiter = _waiter;
    if (waiter == null || waiter.isCompleted) {
      return;
    }
    _waiter = null;
    waiter.complete(null);
  }

  void _schedule() {
    if (_pumping) {
      return;
    }
    final waiter = _waiter;
    if (waiter == null || waiter.isCompleted) {
      return;
    }
    _pumping = true;
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await _pull();
    } finally {
      _pumping = false;
      _schedule();
    }
  }

  Future<void> _pull() async {
    while (true) {
      final waiter = _waiter;
      if (waiter == null || waiter.isCompleted) {
        return;
      }
      final ready = _take();
      if (ready != null) {
        _succeed(waiter, ready);
        return;
      }
      if (_buffer.length > _cap) {
        await _overflow(waiter);
        return;
      }
      if (_ended) {
        await _finishEnd(waiter);
        return;
      }
      if (_session._closeCode != null) {
        final leftover = _take();
        if (leftover == null) {
          _buffer.clear();
        }
        _succeed(waiter, leftover);
        return;
      }
      final BrowserReadResult chunk;
      try {
        chunk = await _stream.readChunk();
      } on Object catch (error, stack) {
        // A failure that is not the transport ending the stream reaches the reader; it is not an end, and not a loop.
        if (identical(_waiter, waiter) && !waiter.isCompleted) {
          _waiter = null;
          waiter.completeError(error, stack);
        }
        return;
      }
      if (!identical(_waiter, waiter) || waiter.isCompleted) {
        if (chunk.bytes != null) {
          _add(chunk.bytes!);
        }
        return;
      }
      if (chunk.resetCode != null) {
        _notePeerReset(StreamResetCode.fromByte(chunk.resetCode!));
        _succeed(waiter, null);
        return;
      }
      if (chunk.done) {
        _ended = true;
        continue;
      }
      _add(chunk.bytes ?? Uint8List(0));
    }
  }

  Future<void> _overflow(Completer<Uint8List?> waiter) async {
    _buffer.clear();
    if (_control) {
      unawaited(_session.beginClose(SessionCloseCode.protocolViolation));
      if (!waiter.isCompleted) {
        _succeed(waiter, null);
      }
      return;
    }
    if (await _refuse(waiter, StreamResetCode.tooLarge)) {
      _succeed(waiter, null);
    }
  }

  Future<void> _finishEnd(Completer<Uint8List?> waiter) async {
    if (_buffer.isEmpty || _session._closeCode != null) {
      _buffer.clear();
      _succeed(waiter, null);
      return;
    }
    _buffer.clear();
    if (_control) {
      unawaited(_session.beginClose(SessionCloseCode.protocolViolation));
      if (!waiter.isCompleted) {
        _succeed(waiter, null);
      }
      return;
    }
    if (await _refuse(waiter, StreamResetCode.frameError)) {
      _succeed(waiter, null);
    }
  }

  /// Resets the stream for a frame this binding refuses. A failure of the reset ends the read of the caller with that
  /// failure; false then, and the read is already completed.
  Future<bool> _refuse(
    Completer<Uint8List?> waiter,
    StreamResetCode code,
  ) async {
    try {
      await _reset(code);
      return true;
    } on Object catch (error, stack) {
      if (identical(_waiter, waiter) && !waiter.isCompleted) {
        _waiter = null;
        waiter.completeError(error, stack);
      }
      return false;
    }
  }

  /// This binding refuses a frame itself (too large, no `END`): it resets the stream and keeps the code as the
  /// [refusal], so the reader of the stream learns why its read ended.
  Future<void> _reset(StreamResetCode code) async {
    if (_torn) {
      // The caller reset the stream, or the session ended it: nothing is refused here, and nothing is reset twice.
      return;
    }
    _refusal ??= code;
    await reset(code);
  }

  void _succeed(Completer<Uint8List?> waiter, Uint8List? frame) {
    if (!identical(_waiter, waiter) || waiter.isCompleted) {
      return;
    }
    _waiter = null;
    waiter.complete(frame);
  }

  void _add(Uint8List chunk) {
    const lookahead = 64 * 1024;
    final limit = _cap + lookahead;
    if (_buffer.length >= limit || chunk.isEmpty) {
      return;
    }
    final room = limit - _buffer.length;
    _buffer.add(
      chunk.length <= room ? chunk : Uint8List.sublistView(chunk, 0, room),
    );
  }

  Uint8List? _take() {
    if (_buffer.isEmpty) {
      return null;
    }
    final view = _buffer.peek();
    final read = FrameCodec.tryRead(
      view,
      SessionTransportKind.webTransport,
      SessionLimits.frameCeiling,
    );
    if (read.reason == FrameReason.none) {
      final frame = Uint8List.sublistView(view, 0, read.consumed);
      final copy = Uint8List.fromList(frame);
      _buffer.discard(read.consumed);
      return copy;
    }
    if (read.reason == FrameReason.underRead) {
      return null;
    }
    if (read.reason == FrameReason.frameTooLarge) {
      final header = _headerLength(view);
      final copy = Uint8List.fromList(Uint8List.sublistView(view, 0, header));
      _buffer.clear();
      return copy;
    }
    final copy = Uint8List.fromList(view);
    _buffer.clear();
    return copy;
  }

  int _headerLength(Uint8List view) {
    final length = SessionVarint.tryRead(view, 1);
    if (length.reason != FrameReason.none) {
      return view.length;
    }
    return length.nextOffset;
  }

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    final previous = _tail;
    final gate = Completer<void>();
    _tail = gate;
    // [terminal] does not start a second write. The browser writer is the bound.
    final result = _write(previous, frame, abandon);
    unawaited(
      result.then<void>(
        (_) {
          gate.complete();
        },
        onError: (Object _, StackTrace _) {
          gate.complete();
        },
      ),
    );
    return result;
  }

  Future<void> _write(
    Completer<void>? previous,
    Uint8List frame,
    Future<void>? abandon,
  ) async {
    if (previous != null) {
      if (abandon == null) {
        await previous.future;
      } else {
        final winner = await _soonest(
          previous.future.then<Object?>((_) => const _Ready()),
          abandon.then<Object?>((_) => const _Left()),
        );
        if (winner is _Left) {
          throw const SessionCancelled();
        }
      }
    }
    final pending = _writeNoting(frame);
    if (abandon == null) {
      await pending;
      return;
    }
    final winner = await _soonest(
      pending.then<Object?>((_) => const _Ready()),
      abandon.then<Object?>((_) => const _Left()),
    );
    if (winner is _Left) {
      // The browser cannot retract a write already given to the writer.
      await pending;
      return;
    }
    await pending;
  }

  /// Writes [frame]; a write that fails because the peer stopped the stream records the peer's reset, as a read that meets
  /// it does (OT-SES-201), so the session layer can tell it from a failure of this side's transport.
  Future<void> _writeNoting(Uint8List frame) async {
    try {
      await _stream.write(frame);
    } on BrowserStreamResetException catch (reset) {
      // After this side reset the stream, the writer rejects with the reset it stored, which is ours: it is no reset of the
      // peer, and `peerReset` stays the peer's only.
      if (!_torn && _refusal == null) {
        _notePeerReset(StreamResetCode.fromByte(reset.code));
      }
      throw StateError('The peer reset the stream.');
    }
  }

  @override
  Future<void> finish() async {
    await _stream.finishWriter();
  }

  @override
  Future<void> reset(StreamResetCode code) {
    _torn = true;
    return _endBothSides(_stream, code.wire);
  }
}

/// Aborts the writer and cancels the reader of [stream] with [code]. Each is done whatever the other did, so a pending
/// read ends and the writer is not left open; a failure of one is thrown as it is, and failures of both are thrown
/// together (a [ParallelWaitError]). A side that the transport already ended does not fail (the stream's own contract).
Future<void> _endBothSides(BrowserBidiStream stream, int code) => _waitForAll([
  stream.abortWriter(code),
  stream.cancelReader(streamErrorCode: code),
]);

/// Waits for every one of [futures]: a failure of one is thrown as it is, and failures of several together (a
/// [ParallelWaitError] that holds each).
Future<void> _waitForAll(List<Future<void>> futures) async {
  try {
    await futures.wait;
  } on ParallelWaitError<List<void>, List<AsyncError?>> catch (failure) {
    final errors = failure.errors.whereType<AsyncError>().toList();
    if (errors.length == 1) {
      Error.throwWithStackTrace(errors.single.error, errors.single.stackTrace);
    }
    rethrow;
  }
}

/// The first future to complete. A later completion is ignored, including an error.
Future<Object?> _soonest(Future<Object?> first, Future<Object?> second) {
  final outcome = Completer<Object?>();
  for (final candidate in <Future<Object?>>[first, second]) {
    unawaited(
      candidate.then<void>(
        (value) {
          if (!outcome.isCompleted) {
            outcome.complete(value);
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!outcome.isCompleted) {
            outcome.completeError(error, stack);
          }
        },
      ),
    );
  }
  return outcome.future;
}

final class _Ready {
  const _Ready();
}

final class _Left {
  const _Left();
}

/// A capped byte buffer. One stream holds at most the frame ceiling plus one header.
final class _Buffer {
  Uint8List _bytes = Uint8List(64);
  var _length = 0;

  int get length => _length;

  bool get isEmpty => _length == 0;

  void add(Uint8List chunk) {
    if (chunk.isEmpty) {
      return;
    }
    _grow(_length + chunk.length);
    _bytes.setRange(_length, _length + chunk.length, chunk);
    _length += chunk.length;
  }

  Uint8List peek() => Uint8List.sublistView(_bytes, 0, _length);

  void discard(int count) {
    if (count >= _length) {
      _length = 0;
      return;
    }
    _bytes.setRange(0, _length - count, _bytes, count);
    _length -= count;
  }

  void clear() => _length = 0;

  void _grow(int size) {
    if (size <= _bytes.length) {
      return;
    }
    var next = _bytes.length;
    while (next < size) {
      next *= 2;
    }
    final grown = Uint8List(next)..setRange(0, _length, _bytes);
    _bytes = grown;
  }
}
