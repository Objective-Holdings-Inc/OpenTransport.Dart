import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'websocket_close.dart';
import 'websocket_port.dart';

/// Binds the client side of a session to an upgraded WebSocket (spec/session.md section 11).
///
/// Every message is a shortest QUIC varint stream id and one frame (OT-SES-900); the control stream
/// is id 0 and each operation stream takes the next id at its first write, so the `OPEN` frames go out
/// in id order (OT-SES-901). A text message, a message the codec refuses, a `RESET` on the control
/// stream, and a frame for an id this client did not open or that is over close the session
/// `protocol-violation` (OT-SES-900, OT-SES-910). A direction ends with its terminal frame, `END` or
/// `PROBLEM` (OT-SES-910); `finish` sends nothing. `reset` sends `RESET` and discards the frames of
/// that id until the peer's answer or its terminal frame; a peer `RESET` on a stream whose own
/// direction has not ended is answered with `RESET` `cancel` (OT-SES-920). A stream buffers at most
/// the message limit and is reset `overloaded` past it; the session buffers at most
/// [SessionLimits.sessionBufferedBytes] and closes `overloaded` past it (OT-SES-930).
///
/// When [port] observes pings and pongs, a session that received no whole message, ping or pong for
/// [SessionLimits.webSocketSilenceSeconds], or whose inbound message has not arrived whole 30 s
/// after its first byte regardless of interleaved pings and pongs, closes the connection with a
/// close frame that carries no status code and reports `going-away` (OT-SES-940). If silence
/// expires while a frame write is in flight (OT-SES-943), the silence close waits until that write
/// is taken (close with no status code, `going-away`) or the 30 s write bound aborts the transport
/// without a close frame (`overloaded`), whichever comes first. [clock] times that silence.
DuplexSession bindWebSocketSession({
  required WebSocketPort port,
  required SessionCodecKind codec,
  SessionClock clock = const SystemSessionClock(),
}) => _WebSocketDuplex(port, codec, clock);

final class _WebSocketDuplex implements DuplexSession, LostConnection {
  _WebSocketDuplex(this._port, this.codec, this._clock) {
    _control = _MuxStream(this, 0);
    _streams[0] = _control;
    _live.add(_control);
    // The port's events end after the peer's close or the end of the connection.
    _port.events.listen(_onEvent, onDone: _onDone);
    if (_port case final WriteTrackablePort port) {
      port
        ..onWriteTaken = _onPortWriteTaken
        ..onIncompleteMessage = _onIncompleteMessage;
    }
    if (_port.observesControlFrames) {
      _armSilence();
      if (_port case final WriteTrackablePort port
          when port.hasIncompleteMessage) {
        _armIncompleteMessage();
      }
    }
  }

  static const Duration _silence = Duration(
    seconds: SessionLimits.webSocketSilenceSeconds,
  );

  final WebSocketPort _port;
  final SessionClock _clock;
  final Map<int, _MuxStream> _streams = {};

  /// Every stream that is not over, with an id or still without one.
  final Set<_MuxStream> _live = {};

  /// The ids of the streams this side sent a `RESET` for and has not read the answer to (OT-SES-923): the number alone, no stream
  /// and no buffer. At most [_maxAwaitingAnswer].
  final Set<int> _awaitingAnswer = {};

  /// The most ids that wait for the answer to a `RESET`, for a server and a client alike: fixed, no option (OT-SES-923).
  static const int _maxAwaitingAnswer = 1024;
  final Completer<void> _closed = Completer<void>();
  late final _MuxStream _control;
  SessionTimer? _silenceTimer;
  SessionTimer? _incompleteMessageTimer;
  SessionCloseCode? _closeCode;
  int _nextId = 1;
  int _held = 0;
  int _inFlightWrites = 0;
  bool _silenceExpired = false;

  /// Whether a send failed: the connection is gone, and its close is on the way from the port.
  bool _lost = false;

  @override
  final SessionCodecKind codec;

  @override
  SessionTransportKind get transport => SessionTransportKind.webSocket;

  @override
  DuplexStream get control => _control;

  @override
  SessionCloseCode? get closeCode => _closeCode;

  @override
  Future<void> get whenClosed => _closed.future;

  @override
  Stream<Uint8List> get datagrams => const Stream<Uint8List>.empty();

  @override
  Stream<DuplexStream> acceptStreams() => const Stream<DuplexStream>.empty();

  @override
  Future<DuplexStream> openStream() async {
    if (_closeCode != null || _lost) {
      throw StateError('The session is closed.');
    }
    final stream = _MuxStream(this, null);
    _live.add(stream);
    return stream;
  }

  @override
  Future<void> sendDatagram(Uint8List payload) =>
      close(SessionCloseCode.protocolViolation);

  @override
  Future<void> close(SessionCloseCode code) async {
    if (_closeCode != null) {
      return;
    }
    _closeCode = code;
    _end();
    await _port.close(webSocketCloseCode(code), code.reason);
  }

  @override
  void cancelPending() {
    for (final stream in _live.toList()) {
      stream.cancelRead();
    }
  }

  int _assign(_MuxStream stream) {
    final id = _nextId++;
    _streams[id] = stream;
    return id;
  }

  void _forget(int id) {
    final stream = _streams.remove(id);
    _live.remove(stream);
  }

  bool _hold(int bytes) {
    if (_held + bytes > SessionLimits.sessionBufferedBytes) {
      return false;
    }
    _held += bytes;
    return true;
  }

  void _release(int bytes) {
    if (bytes < 0 || bytes > _held) {
      // A defect of this binding, never a failure of a transport: it is no `StateError`, which the writers treat as a
      // stream that closed.
      throw _BudgetError(
        'released $bytes bytes of the session budget, $_held are held',
      );
    }
    _held -= bytes;
  }

  /// The payload length of the session frame [frame] (its type, its varint length, its payload): what OT-SES-930 charges, plus
  /// 64. The bytes that are there, when the length declares more; a frame that cannot be read is charged whole.
  static int _payloadLength(Uint8List frame) {
    final length = SessionVarint.tryRead(frame, 1);
    if (length.reason != FrameReason.none) {
      return frame.length;
    }
    final present = frame.length - length.nextOffset;
    return length.value < present ? length.value : present;
  }

  /// Sends one message. The payload of its frame plus 64 count toward [SessionLimits.sessionBufferedBytes] until the port
  /// took them; past the budget the session closes `overloaded` (OT-SES-930) and the send fails.
  Future<void> _send(int id, Uint8List frame) async {
    final message = BytesBuilder(copy: false);
    SessionVarint.write(message, id);
    message.add(frame);
    final bytes = message.takeBytes();
    final charge = _payloadLength(frame) + SessionLimits.frameHoldOverhead;
    if (!_hold(charge)) {
      await close(SessionCloseCode.overloaded);
      throw const WebSocketSendFailed('the session buffer is full');
    }
    var taken = false;
    _inFlightWrites++;
    try {
      await _port.send(bytes);
      taken = true;
    } finally {
      _inFlightWrites--;
      _release(charge);
    }
    if (taken &&
        _silenceExpired &&
        _closeCode == null &&
        !_portIsClosingOrClosed) {
      loseConnection();
    }
  }

  /// A frame the session writes itself (a `RESET`). A failed send means the connection is gone: the
  /// port ends its events with the close, which sets [closeCode], and nothing more is written.
  Future<void> _sendOwn(int id, Uint8List frame) async {
    try {
      await _send(id, frame);
    } on WebSocketSendFailed {
      _lost = true;
    }
  }

  void _onEvent(WebSocketEvent event) {
    switch (event) {
      case WebSocketBinary(:final bytes):
        _heard();
        _onMessage(bytes);
      case WebSocketPing() || WebSocketPong():
        _heard();
      case WebSocketText() || WebSocketMalformed():
        unawaited(close(SessionCloseCode.protocolViolation));
      case WebSocketTooLarge():
        unawaited(close(SessionCloseCode.overloaded));
      case WebSocketClosed(:final code, :final reason):
        _observe(mapWebSocketClose(code, reason));
    }
  }

  void _onDone() => _observe(SessionCloseCode.goingAway);

  void _heard() {
    if (_closeCode != null || _silenceExpired || !_port.observesControlFrames) {
      return;
    }
    _armSilence();
  }

  void _armSilence() {
    final timer = _clock.schedule(_silence, () {
      _silenceTimer = null;
      _onSilenceExpired();
    });
    _silenceTimer?.cancel();
    _silenceTimer = timer;
  }

  void _armIncompleteMessage() {
    final timer = _clock.schedule(_silence, () {
      _incompleteMessageTimer = null;
      _onSilenceExpired();
    });
    _incompleteMessageTimer?.cancel();
    _incompleteMessageTimer = timer;
  }

  bool get _hasWriteInFlight {
    if (_inFlightWrites > 0) {
      return true;
    }
    final port = _port;
    return port is WriteTrackablePort && port.hasWriteInFlight;
  }

  bool get _portIsClosingOrClosed {
    final port = _port;
    return port is WriteTrackablePort && port.isClosingOrClosed;
  }

  void _onPortWriteTaken() {
    if (_silenceExpired && _closeCode == null && !_portIsClosingOrClosed) {
      loseConnection();
    }
  }

  void _onIncompleteMessage(bool started) {
    if (_closeCode != null || _silenceExpired || !_port.observesControlFrames) {
      return;
    }
    if (started) {
      _armIncompleteMessage();
    } else {
      _incompleteMessageTimer?.cancel();
      _incompleteMessageTimer = null;
    }
  }

  void _onSilenceExpired() {
    if (_closeCode != null) {
      return;
    }
    if (_portIsClosingOrClosed) {
      // The port has already started closing or aborted (for example OT-SES-943 overloaded in the
      // same clock tick, or a peer close, malformed, or oversized event); its event must not be
      // overwritten with going-away.
      return;
    }
    if (_hasWriteInFlight) {
      // OT-SES-943: silence expired during a started write; end the connection with no close
      // code once the write is taken, or let the 30 s write bound abort `overloaded` first.
      _silenceExpired = true;
      _silenceTimer?.cancel();
      _silenceTimer = null;
      _incompleteMessageTimer?.cancel();
      _incompleteMessageTimer = null;
      return;
    }
    // Not a session close: there is no code to send (OT-SES-940, OT-SES-242).
    loseConnection();
  }

  @override
  void loseConnection() {
    if (_closeCode != null) {
      return;
    }
    // A close with no status code, so no session close code is written (OT-SES-264, OT-SES-242).
    _closeCode = SessionCloseCode.goingAway;
    _end();
    unawaited(_port.close(null, ''));
  }

  void _onMessage(Uint8List bytes) {
    if (_closeCode != null) {
      return;
    }
    final read = WebsocketMessage.tryRead(bytes, SessionLimits.messagePayload);
    final frame = read.frame;
    if (read.reason == FrameReason.frameTooLarge) {
      // A server-to-client frame above the message limit resets its operation stream `too-large`
      // (section 12); on the control stream or an unknown id it is a protocol violation.
      final id = SessionVarint.tryRead(bytes, 0);
      if (id.reason == FrameReason.none && _awaitingAnswer.contains(id.value)) {
        // A frame of an id that this side reset is discarded, whatever its size, until the answer or the peer's terminal frame
        // (OT-SES-920): a terminal frame that is too large is the terminal frame all the same, and frees the id.
        if (id.nextOffset < bytes.length &&
            _MuxStream._isTerminal(bytes[id.nextOffset])) {
          _awaitingAnswer.remove(id.value);
        }
        return;
      }
      final stream = id.reason == FrameReason.none ? _streams[id.value] : null;
      if (stream != null && !stream._isControl) {
        unawaited(stream._refuse(StreamResetCode.tooLarge));
        return;
      }
    }
    if (read.reason != FrameReason.none || frame == null) {
      unawaited(close(SessionCloseCode.protocolViolation));
      return;
    }
    if (_awaitingAnswer.contains(read.streamId)) {
      // OT-SES-920: a side that sent a `RESET` discards the frames of that id until it reads the answer or the peer's terminal
      // frame of the direction it reset, and then forgets the id.
      if (frame.type == FrameType.reset ||
          _MuxStream._isTerminal(frame.type.wire)) {
        _awaitingAnswer.remove(read.streamId);
      }
      return;
    }
    final stream = _streams[read.streamId];
    if (stream == null &&
        frame.type == FrameType.reset &&
        read.streamId != 0 &&
        read.streamId < _nextId) {
      // OT-SES-922: a `RESET` for an id that this side opened and holds no stream for (the stream is over, or was reset and
      // answered) is dropped: not answered, no code changes, the session goes on. A `RESET` for an id that was never
      // opened, and a frame that is no `RESET` for an id that is over, are the violations below (OT-SES-910).
      return;
    }
    if (stream == null ||
        (read.streamId == 0 && frame.type == FrameType.reset)) {
      unawaited(close(SessionCloseCode.protocolViolation));
      return;
    }
    final encoded = Uint8List.sublistView(
      bytes,
      SessionVarint.size(read.streamId),
    );
    stream._receive(frame, encoded);
  }

  void _observe(SessionCloseCode code) {
    _closeCode ??= code;
    _end();
  }

  void _end() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
    _incompleteMessageTimer?.cancel();
    _incompleteMessageTimer = null;
    if (_port case final WriteTrackablePort port) {
      port
        ..onWriteTaken = null
        ..onIncompleteMessage = null;
    }
    for (final stream in _live.toList()) {
      stream._abandon();
    }
    _live.clear();
    _streams.clear();
    _awaitingAnswer.clear();
    if (!_closed.isCompleted) {
      _closed.complete();
    }
  }
}

final class _MuxStream implements DuplexStream {
  _MuxStream(this._duplex, this._id);

  final _WebSocketDuplex _duplex;
  final Queue<Uint8List> _inbound = Queue<Uint8List>();
  int? _id;
  int _queued = 0;

  /// What each frame of [_inbound] is charged to the session budget, in the same order.
  final Queue<int> _charges = Queue<int>();
  Completer<Uint8List?>? _waiter;
  StreamResetCode? _peerReset;
  StreamResetCode? _refusal;
  final Completer<StreamResetCode> _peerResetSignal =
      Completer<StreamResetCode>();
  bool _localEnded = false;
  bool _peerEnded = false;
  bool _resetSent = false;
  bool _abandoned = false;

  bool get _isControl => _id == 0;

  @override
  StreamResetCode? get peerReset => _peerReset;

  @override
  StreamResetCode? get refusal => _refusal;

  /// This binding refuses a frame of the stream: it resets the stream and keeps the code as the [refusal].
  Future<void> _refuse(StreamResetCode code) {
    if (_resetSent || _abandoned || _peerReset != null) {
      return Future<void>.value();
    }
    _refusal ??= code;
    return reset(code);
  }

  @override
  Future<StreamResetCode> get whenPeerReset => _peerResetSignal.future;

  void _notePeerReset(StreamResetCode code) {
    _peerReset = code;
    if (!_peerResetSignal.isCompleted) {
      _peerResetSignal.complete(code);
    }
  }

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) async {
    if (_abandoned || _duplex._closeCode != null || _duplex._lost) {
      throw StateError('The session is closed.');
    }
    if (_resetSent || _peerReset != null) {
      // The stream was reset; nothing more is sent on it (OT-SES-920).
      return;
    }
    if (_localEnded) {
      throw StateError('This direction of the stream has ended.');
    }
    if (frame.isEmpty) {
      throw ArgumentError.value(frame, 'frame', 'a frame is at least one byte');
    }
    final id = _id ??= _duplex._assign(this);
    if (!_isControl && _isTerminal(frame[0])) {
      _localEnded = true;
      if (_peerEnded) {
        _duplex._forget(id);
      }
    }
    // [terminal] reserves nothing: a WebSocket has no per-stream flow control (OT-SES-930).
    final sent = _duplex._send(id, frame);
    try {
      if (abandon == null) {
        await sent;
        return;
      }
      // The frame is already with the transport; an abandon only stops this wait.
      await Future.any<void>([sent, abandon]);
    } on WebSocketSendFailed {
      _duplex._lost = true;
      throw StateError('The session is closed.');
    }
  }

  @override
  Future<Uint8List?> read() {
    if (_waiter != null) {
      throw StateError('A read is already in progress.');
    }
    if (_inbound.isNotEmpty) {
      return Future<Uint8List?>.value(_take());
    }
    if (_ended) {
      return Future<Uint8List?>.value();
    }
    final waiter = Completer<Uint8List?>();
    _waiter = waiter;
    return waiter.future;
  }

  bool get _ended =>
      _abandoned ||
      _resetSent ||
      _peerReset != null ||
      _peerEnded ||
      _duplex._closeCode != null;

  @override
  void cancelRead() => _wake(null);

  @override
  Future<void> finish() async {
    _localEnded = true;
    final id = _id;
    if (id != null && _peerEnded) {
      _duplex._forget(id);
    }
  }

  @override
  Future<void> reset(StreamResetCode code) async {
    // A stream the client gives up on delivers nothing more: what it still holds goes back to the session
    // budget, a PROBLEM or END kept after a peer RESET included. `_drop` zeroes the count, so a later
    // reset releases nothing twice.
    _drop();
    _wake(null);
    if (_resetSent || _abandoned || _peerReset != null) {
      return;
    }
    final id = _id;
    _resetSent = true;
    _localEnded = true;
    if (id == null) {
      // Nothing of this stream is on the wire: there is no stream to reset.
      _duplex._live.remove(this);
      return;
    }
    if (_duplex._closeCode != null || _duplex._lost) {
      return;
    }
    // A stream that is over (both directions ended) is reset all the same when the caller or the binding refuses a frame: the
    // RESET waits for nothing and holds no id (OT-SES-920, OT-SES-923), and the peer drops it (OT-SES-922).
    if (!_isControl) {
      // The stream is released and its id is kept, only when the RESET waits for an answer (OT-SES-923): not when the peer's
      // direction has ended (OT-SES-920). At most 1,024 ids wait; the RESET that would make the 1,025th is not sent, the
      // session closes `overloaded` instead.
      _duplex._forget(id);
      if (!_peerEnded) {
        if (_duplex._awaitingAnswer.length >=
            _WebSocketDuplex._maxAwaitingAnswer) {
          await _duplex.close(SessionCloseCode.overloaded);
          return;
        }
        _duplex._awaitingAnswer.add(id);
      }
    }
    await _duplex._sendOwn(id, FrameBytes.encode(SessionFrame.reset(code)));
  }

  void _receive(SessionFrame frame, Uint8List encoded) {
    final id = _id!;
    final isReset = frame.type == FrameType.reset;
    if (_resetSent) {
      // Discard until the answer or the peer's terminal frame, then forget the id (OT-SES-920).
      if (isReset || _isTerminal(frame.type.wire)) {
        _duplex._forget(id);
      }
      return;
    }
    if (isReset) {
      // When the peer's terminal frame is already queued (a PROBLEM before RESET cancel, OT-SES-332, or
      // before RESET too-large, OT-SES-340), the queue is kept and reads drain it. Otherwise the stream
      // delivers nothing more, so what it held goes back to the session budget.
      final terminalQueued = _peerEnded;
      if (!terminalQueued) {
        _drop();
      }
      _notePeerReset(StreamResetCode.fromByte(frame.resetCode!));
      _peerEnded = true;
      _duplex._forget(id);
      if (!_localEnded) {
        _localEnded = true;
        unawaited(
          _duplex._sendOwn(
            id,
            FrameBytes.encode(SessionFrame.reset(StreamResetCode.cancel)),
          ),
        );
      }
      if (_inbound.isEmpty) {
        _wake(null);
      }
      return;
    }
    if (_peerEnded) {
      // A frame after the peer's terminal frame on this direction.
      unawaited(_refuse(StreamResetCode.frameError));
      return;
    }
    final cap = _isControl
        ? SessionLimits.controlPayload
        : SessionLimits.messagePayload;
    // One frame at the cap is always taken, header included (OT-SES-930).
    if (_queued > 0 && _queued + encoded.length > cap) {
      if (_isControl) {
        unawaited(_duplex.close(SessionCloseCode.overloaded));
      } else {
        unawaited(_refuse(StreamResetCode.overloaded));
      }
      return;
    }
    // Every frame held is charged its payload plus 64 bytes, the object that holds it (OT-SES-930).
    final charge = frame.payload.length + SessionLimits.frameHoldOverhead;
    if (!_duplex._hold(charge)) {
      unawaited(_duplex.close(SessionCloseCode.overloaded));
      return;
    }
    _queued += encoded.length;
    _charges.add(charge);
    _inbound.add(Uint8List.fromList(encoded));
    if (!_isControl && _isTerminal(frame.type.wire)) {
      _peerEnded = true;
      if (_localEnded) {
        _duplex._forget(id);
      }
    }
    final waiter = _waiter;
    if (waiter != null) {
      _waiter = null;
      waiter.complete(_take());
    }
  }

  Uint8List _take() {
    final frame = _inbound.removeFirst();
    _queued -= frame.length;
    _duplex._release(_charges.removeFirst());
    return frame;
  }

  void _drop() {
    _duplex._release(_charges.fold(0, (sum, charge) => sum + charge));
    _charges.clear();
    _queued = 0;
    _inbound.clear();
  }

  void _abandon() {
    _abandoned = true;
    _drop();
    _wake(null);
  }

  void _wake(Uint8List? frame) {
    final waiter = _waiter;
    if (waiter == null) {
      return;
    }
    _waiter = null;
    waiter.complete(frame);
  }

  static bool _isTerminal(int type) =>
      type == FrameType.end.wire || type == FrameType.problem.wire;
}

/// The accounting of the session budget broke (a release of more than is held): a defect of this binding.
final class _BudgetError extends Error {
  _BudgetError(this.message);

  final String message;

  @override
  String toString() => 'The session buffer budget: $message';
}
