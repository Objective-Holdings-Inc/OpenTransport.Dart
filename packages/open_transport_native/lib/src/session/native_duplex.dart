import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import '../native/native_status.dart';
import '../native/native_transport.dart';
import 'peer_close.dart';

/// A no-op lifetime for tests that do not load the native core.
final class NoNativeLifetime implements NativeLifetime {
  /// Creates a lifetime that records nothing.
  const NoNativeLifetime();

  @override
  void bind(Finalizable owner, int handle, {required bool session}) {}

  @override
  void release(Finalizable owner) {}
}

/// Opens a [DuplexSession] on [transport].
///
/// [url] must be an `https` URL with a host and no userinfo, query, fragment,
/// or port 0; invalid URLs are refused with [ArgumentError] before [transport]
/// is called. The control stream is the first bidirectional stream, carried in
/// the connect completion. [dangerousAllowAnyCertificate] skips certificate
/// name and chain checks. It is off by default and is for tests. [idleTimeout]
/// and [keepAliveInterval] are refused unless they are whole milliseconds
/// inside OT-SES-021, before [transport] is called.
///
/// [connectTimeout] bounds the entire native connect, including the native
/// core's bounded pre-session retry when the peer aborts the initial HTTP/3
/// `CONNECT` stream with `H3_SETTINGS_ERROR` (`0x109` / 265: `RESET_STREAM`
/// while awaiting the `CONNECT` response, or `STOP_SENDING` only while the
/// `CONNECT` request is still being written; once the request write completes,
/// only `RESET_STREAM` triggers retry; up to 3 total attempts with 25 ms then
/// 75 ms backoff; connection-level `CONNECTION_CLOSE` is never retried). This
/// adapter makes one [NativeTransport.connect] call and never adds a second
/// retry layer; if [connectTimeout] expires while a native connect is still in
/// flight, any late-completing handle is closed immediately.
Future<DuplexSession> openNativeSession({
  required Uri url,
  required SessionCodecKind codec,
  required NativeTransport transport,
  NativeLifetime lifetime = const NoNativeLifetime(),
  List<Uint8List> serverCertificateHashes = const [],
  bool dangerousAllowAnyCertificate = false,
  String? connectHost,
  Map<String, String> headers = const {},
  Duration idleTimeout = const Duration(
    seconds: SessionLimits.idleTimeoutSeconds,
  ),
  Duration keepAliveInterval = const Duration(
    seconds: SessionLimits.keepAliveIntervalSeconds,
  ),
  Duration connectTimeout = const Duration(seconds: 15),
}) async {
  _checkUrl(url);
  final idleMs = _millis(
    idleTimeout,
    'idleTimeout',
    SessionLimits.idleTimeoutFloorSeconds * 1000,
    SessionLimits.maximumCredentialLifetimeHours * 3600 * 1000,
  );
  final keepAliveMs = _millis(
    keepAliveInterval,
    'keepAliveInterval',
    SessionLimits.keepAliveIntervalMinimumSeconds * 1000,
    SessionLimits.keepAliveIntervalMaximumSeconds * 1000,
  );
  if (connectTimeout <= Duration.zero) {
    throw ArgumentError.value(
      connectTimeout,
      'connectTimeout',
      'connectTimeout must be positive',
    );
  }
  final connectTimeoutMs = connectTimeout.inMilliseconds > 0
      ? connectTimeout.inMilliseconds
      : 1;
  final hashes = _hashes(serverCertificateHashes);
  final headerBytes = _headers(codec, headers);
  final pending = transport.connect(
    url: url.toString(),
    connectHost: connectHost,
    hashes: hashes,
    allowAnyCertificate: dangerousAllowAnyCertificate,
    headers: headerBytes,
    idleMs: idleMs,
    keepAliveMs: keepAliveMs,
    connectTimeoutMs: connectTimeoutMs,
  );
  final NativeReply reply;
  try {
    reply = await pending.timeout(connectTimeout);
  } on TimeoutException {
    unawaited(
      pending.then((late) {
        if (late.status == NativeStatus.ok) {
          transport.close(late.handle, 0, Uint8List(0));
        }
      }),
    );
    throw NativeConnectException('the native connect timed out: $url');
  }
  if (reply.status == NativeStatus.rejected) {
    throw NativeConnectException.rejected(reply.handle);
  }
  if (reply.status != NativeStatus.ok) {
    throw NativeConnectException(_utf8(reply.data));
  }
  final data = reply.data;
  if (data == null || data.length != 8) {
    transport.close(reply.handle, 0, Uint8List(0));
    throw const NativeConnectException(
      'the connect completion has no control stream',
    );
  }
  final control = ByteData.sublistView(data).getInt64(0, Endian.host);
  return _NativeSession(
    transport: transport,
    lifetime: lifetime,
    codec: codec,
    handle: reply.handle,
    controlHandle: control,
  );
}

/// The native connect failed, or the peer refused it.
final class NativeConnectException implements Exception {
  /// A failed connect with [message].
  const NativeConnectException(this.message) : statusCode = null;

  /// The CONNECT was answered with [statusCode].
  const NativeConnectException.rejected(this.statusCode) : message = null;

  /// The failure text, when the peer did not return an HTTP status.
  final String? message;

  /// The HTTP status, when the CONNECT was refused.
  final int? statusCode;

  @override
  String toString() {
    final statusCode = this.statusCode;
    if (statusCode != null) {
      return 'NativeConnectException: CONNECT refused with HTTP $statusCode';
    }
    return 'NativeConnectException: $message';
  }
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

Uint8List _hashes(List<Uint8List> hashes) {
  final builder = BytesBuilder(copy: false);
  for (final hash in hashes) {
    if (hash.length != 32) {
      throw ArgumentError.value(
        hash.length,
        'serverCertificateHashes',
        'each hash is 32 bytes',
      );
    }
    builder.add(hash);
  }
  return builder.takeBytes();
}

Uint8List _headers(SessionCodecKind codec, Map<String, String> headers) {
  const name = 'wt-available-protocols';
  for (final key in headers.keys) {
    if (key.toLowerCase() == name) {
      throw ArgumentError.value(
        key,
        'headers',
        'wt-available-protocols is set by the session',
      );
    }
    if (key.contains('\u0000')) {
      throw ArgumentError.value(key, 'headers', 'a header name contains NUL');
    }
  }
  final merged = <String, String>{
    name: '"${ProtocolTokens.of(codec)}"',
    ...headers,
  };
  final builder = BytesBuilder(copy: false);
  for (final entry in merged.entries) {
    if (entry.value.contains('\u0000')) {
      throw ArgumentError.value(
        entry.key,
        'headers',
        'a header value contains NUL',
      );
    }
    builder
      ..add(utf8.encode(entry.key))
      ..addByte(0)
      ..add(utf8.encode(entry.value))
      ..addByte(0);
  }
  return builder.takeBytes();
}

String _utf8(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) {
    return 'native call failed';
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return 'native error was not valid UTF-8';
  }
}

final class _NativeSession
    implements DuplexSession, LostConnection, Finalizable {
  _NativeSession({
    required this._transport,
    required this._lifetime,
    required this.codec,
    required this._handle,
    required int controlHandle,
  }) {
    _control = _NativeStream(this, controlHandle, control: true);
    _lifetime
      ..bind(this, _handle, session: true)
      ..bind(_control, controlHandle, session: false);
    unawaited(_watch(WeakReference(this), _transport, _handle));
  }

  final NativeTransport _transport;
  final NativeLifetime _lifetime;
  final int _handle;
  final Completer<void> _done = Completer<void>();
  final List<WeakReference<_NativeStream>> _opened = [];

  @override
  final SessionCodecKind codec;

  late final _NativeStream _control;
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
    final reply = await _transport.openBi(_handle);
    if (reply.status != NativeStatus.ok) {
      throw StateError(_utf8(reply.data));
    }
    final stream = _NativeStream(this, reply.handle, control: false);
    _lifetime.bind(stream, reply.handle, session: false);
    _opened.removeWhere((weak) => weak.target == null);
    _opened.add(WeakReference(stream));
    return stream;
  }

  @override
  Future<void> sendDatagram(Uint8List payload) async {
    if (_sent) {
      return;
    }
    beginClose(SessionCloseCode.protocolViolation);
  }

  @override
  Future<void> close(SessionCloseCode code) async {
    beginClose(code);
  }

  @override
  void cancelPending() {
    _control.cancelRead();
    for (final weak in _opened) {
      weak.target?.cancelRead();
    }
  }

  /// Sets [code] when none is set, completes [whenClosed], and releases the session.
  void beginClose(SessionCloseCode code) {
    final send = _closeCode ?? code;
    _close(code, send.wire, send.reason);
  }

  /// Ends the session as a lost connection (OT-SES-264): the native session is closed with code 0 and no reason, which
  /// the peer reads as `going-away` and which writes no session close code, and this side reports `going-away`.
  @override
  void loseConnection() {
    if (_closeCode != null) {
      return;
    }
    _close(SessionCloseCode.goingAway, 0, '');
  }

  void _close(SessionCloseCode code, int wire, String reason) {
    _observe(code);
    if (_sent) {
      return;
    }
    _sent = true;
    _lifetime.release(this);
    _control.releaseToken();
    for (final weak in _opened) {
      weak.target?.releaseToken();
    }
    final status = _transport.close(
      _handle,
      wire,
      Uint8List.fromList(utf8.encode(reason)),
    );
    if (status != NativeStatus.ok) {
      throw StateError('native close did not release the session');
    }
  }

  void _observe(SessionCloseCode code) {
    _closeCode ??= code;
    cancelPending();
    if (!_done.isCompleted) {
      _done.complete();
    }
  }

  /// Waits for the end of the session without holding it.
  ///
  /// The pending wait outlives the session. A strong reference here would keep a session that was
  /// dropped without [close] reachable, and its finalizer would never release the native slot.
  static Future<void> _watch(
    WeakReference<_NativeSession> weak,
    NativeTransport transport,
    int handle,
  ) async {
    final reply = await transport.waitClosed(handle);
    final session = weak.target;
    if (session == null || session._sent) {
      return;
    }
    final code = reply.status == NativeStatus.peerClose
        ? mapPeerClose(reply.data)
        : SessionCloseCode.goingAway;
    session._observe(code);
  }
}

final class _NativeStream implements DuplexStream, Finalizable {
  _NativeStream(this._session, this._handle, {required this._control});

  final _NativeSession _session;
  final int _handle;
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
  var _nativeRead = false;
  var _ended = false;
  var _sendEnded = false;
  var _terminal = false;
  var _draining = false;
  var _tokenReleased = false;
  Future<void>? _freeing;

  @override
  StreamResetCode? get peerReset => _peerReset;

  @override
  StreamResetCode? get refusal => _refusal;

  @override
  Future<StreamResetCode> get whenPeerReset => _peerResetSignal.future;

  void _notePeerReset(StreamResetCode code) {
    _peerReset = code;
    if (!_peerResetSignal.isCompleted) {
      _peerResetSignal.complete(code);
    }
  }

  void releaseToken() {
    if (_tokenReleased) {
      return;
    }
    _tokenReleased = true;
    _session._lifetime.release(this);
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
    if (_nativeRead) {
      _session._transport.cancelRead(_handle);
    }
    waiter.complete(null);
  }

  void _schedule() {
    if (_pumping || _draining) {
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
        final ready = _take();
        if (ready == null) {
          _buffer.clear();
        }
        _succeed(waiter, ready);
        return;
      }
      if (_tokenReleased) {
        // The stream is freed (a reset, a refusal) or the session released it: the core has no stream to read.
        _succeed(waiter, null);
        return;
      }
      _nativeRead = true;
      final reply = await _session._transport.read(_handle);
      _nativeRead = false;
      if (!identical(_waiter, waiter) || waiter.isCompleted) {
        return;
      }
      final done = await _apply(reply, waiter);
      if (done) {
        return;
      }
    }
  }

  Future<bool> _apply(NativeReply reply, Completer<Uint8List?> waiter) async {
    switch (reply.status) {
      case NativeStatus.ok:
        _add(reply.data ?? Uint8List(0));
        return false;
      case NativeStatus.end:
        _ended = true;
        _freeWhenOver();
        return false;
      case NativeStatus.cancelled:
        if (identical(_waiter, waiter) && !waiter.isCompleted) {
          _waiter = null;
          waiter.complete(null);
        }
        return true;
      case NativeStatus.reset:
        _notePeerReset(StreamResetCode.fromByte(reply.handle));
        _succeed(waiter, null);
        return true;
      case NativeStatus.sessionLost:
        await _session.whenClosed;
        if (identical(_waiter, waiter) && !waiter.isCompleted) {
          _succeed(waiter, null);
        }
        return true;
      default:
        if (identical(_waiter, waiter) && !waiter.isCompleted) {
          _waiter = null;
          waiter.completeError(StateError(_utf8(reply.data)));
        }
        return true;
    }
  }

  Future<void> _overflow(Completer<Uint8List?> waiter) async {
    _buffer.clear();
    if (_control) {
      _session.beginClose(SessionCloseCode.protocolViolation);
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
      _session.beginClose(SessionCloseCode.protocolViolation);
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
  /// [refusal], so the reader of the stream learns why its read ended. The reset frees the stream, as the reset of the
  /// caller does: the call layer that reads a refusal resets nothing, so no one else would free its handle (issue 115).
  Future<void> _reset(StreamResetCode code) async {
    if (_freeing != null || _tokenReleased) {
      // The caller reset the stream, or the session released it: nothing is refused here, and nothing is reset twice.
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
      _noteTerminal(read.frame!.type);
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
    final result = _write(previous, frame, abandon, terminal: terminal);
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
    Future<void>? abandon, {
    required bool terminal,
  }) async {
    // [terminal] does not start a second write. QUIC is the bound.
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
    final pending = _session._transport.write(_handle, frame);
    if (abandon == null) {
      await _wrote(await pending);
      return;
    }
    final winner = await _soonest(
      pending.then<Object?>((reply) => reply),
      abandon.then<Object?>((_) => const _Left()),
    );
    if (winner is _Left) {
      _session._transport.cancelWrite(_handle);
      final reply = await pending;
      if (reply.status == NativeStatus.ok) {
        return;
      }
      if (reply.status == NativeStatus.cancelled) {
        throw const SessionCancelled();
      }
      await _wrote(reply);
      return;
    }
    await _wrote(winner! as NativeReply);
  }

  Future<void> _wrote(NativeReply reply) async {
    switch (reply.status) {
      case NativeStatus.ok:
        return;
      case NativeStatus.cancelled:
        throw const SessionCancelled();
      case NativeStatus.reset:
        _notePeerReset(StreamResetCode.fromByte(reply.handle));
        throw StateError('The peer reset the stream.');
      case NativeStatus.sessionLost:
        await _session.whenClosed;
        throw StateError('The session is closed.');
      default:
        throw StateError(_utf8(reply.data));
    }
  }

  @override
  Future<void> finish() async {
    _session._transport.finish(_handle);
    _sendEnded = true;
    _freeWhenOver();
  }

  /// A stream whose two directions ended is over (OT-SES-333), and the native core keeps its handle until the stream is
  /// freed, so a session that carries many calls held one handle for each until the collector ran the finalizer. The
  /// peer's direction ended with its terminal frame and its FIN and nothing is left to read, and our own was finished (or
  /// stopped by a `PROBLEM`, OT-SES-332): nothing is left to write either. The FIN counts, not the terminal frame alone:
  /// until it has come a refusal of a frame can still reset the stream with its code, which a stream whose two directions
  /// ended no longer needs. A FIN with no terminal frame is no end (OT-SES-331): the call layer refuses it with a reset,
  /// and that reset frees the stream. A reset that is under way owns the free. A write still running is let finish
  /// first. The core finishes, and does not reset, a direction the application finished. The control stream lives as
  /// long as the session (OT-SES-201).
  void _freeWhenOver() {
    if (_control ||
        !_sendEnded ||
        !_terminal ||
        !_ended ||
        !_buffer.isEmpty ||
        _tokenReleased ||
        _freeing != null) {
      return;
    }
    final tail = _tail;
    if (tail != null && !tail.isCompleted) {
      unawaited(tail.future.then((_) => _freeWhenOver()));
      return;
    }
    releaseToken();
    _session._transport.streamFree(_handle);
  }

  /// The terminal frame of a call is the last thing the call layer reads, and the FIN of the peer follows it
  /// (OT-SES-333). Nobody reads on after it, so the FIN is read here, in the background: it ends the peer's direction, and
  /// the stream is freed once ours has ended. Bytes after the frame are left for a read to judge. A peer that never sends
  /// the FIN keeps the handle until the session closes or the collector runs: the read holds the stream weakly, so a
  /// session that is dropped is collected with it. A `PROBLEM` stops our own sending (OT-SES-332).
  void _noteTerminal(FrameType type) {
    if (_control || (type != FrameType.end && type != FrameType.problem)) {
      return;
    }
    _terminal = true;
    if (type == FrameType.problem) {
      _sendEnded = true;
    }
    if (_ended || _draining || !_buffer.isEmpty) {
      return;
    }
    _draining = true;
    unawaited(_readEnd(WeakReference(this), _session._transport, _handle));
  }

  static Future<void> _readEnd(
    WeakReference<_NativeStream> weak,
    NativeTransport transport,
    int handle,
  ) async {
    NativeReply? reply;
    try {
      reply = await transport.read(handle);
    } finally {
      final stream = weak.target;
      if (stream != null) {
        stream._draining = false;
        if (reply != null) {
          stream._endRead(reply);
        }
        stream._schedule();
      }
    }
  }

  void _endRead(NativeReply reply) {
    switch (reply.status) {
      case NativeStatus.end:
        _ended = true;
        _freeWhenOver();
      case NativeStatus.ok:
        _add(reply.data ?? Uint8List(0));
      case NativeStatus.reset:
        _notePeerReset(StreamResetCode.fromByte(reply.handle));
      default:
        break;
    }
  }

  /// Resets and frees the stream once. A later call returns the first call's outcome, whatever its
  /// [code]: only the first code goes on the wire, and a failed first reset fails every later call with
  /// the same error, with no second native call.
  ///
  /// A stream its session already released is gone in the core: no native call is made for it.
  @override
  Future<void> reset(StreamResetCode code) => _freeing ??= _resetAndFree(code);

  Future<void> _resetAndFree(StreamResetCode code) async {
    if (_tokenReleased) {
      return;
    }
    final reply = await _session._transport.reset(_handle, code.wire);
    if (reply.status != NativeStatus.ok) {
      throw StateError(_utf8(reply.data));
    }
    if (_tokenReleased) {
      return;
    }
    releaseToken();
    _session._transport.streamFree(_handle);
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
