import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'hpack.dart';
import 'io_port.dart';
import 'upgrade.dart';

/// The raw byte transport under [Http2WebSocket]: a [RawSecureSocket] in production or an
/// in-memory test double.
abstract interface class Http2Transport {
  /// The bytes sent by the peer. Listened to once.
  Stream<Uint8List> get input;

  /// Completes when the underlying transport closes or fails (used to observe async write/reset
  /// errors cleanly so they never escape to the zone).
  Future<void> get done;

  /// Queues [bytes] to send.
  void add(Uint8List bytes);

  /// Flushes queued bytes to the transport. Must not be called concurrently.
  Future<void> flush();

  /// Ends the transport immediately.
  void destroy();
}

/// Adapts a `dart:io` [RawSecureSocket] (and its underlying [RawSocket]) to [Http2Transport] so
/// the caller retains ownership of the OS socket through both TLS handshake and teardown.
final class RawSecureSocketHttp2Transport implements Http2Transport {
  /// Wraps [_socket] and its underlying [_rawSocket].
  RawSecureSocketHttp2Transport(this._socket, this._rawSocket) {
    _sub = _socket.listen(
      _onEvent,
      onError: (Object error, StackTrace stackTrace) {
        if (!_done.isCompleted) {
          _done.completeError(error, stackTrace);
        }
        _failFlushers(error);
        if (!_input.isClosed) {
          unawaited(_input.close());
        }
      },
      onDone: () {
        if (!_done.isCompleted) {
          _done.complete();
        }
        _failFlushers(StateError('the connection is closed'));
        if (!_input.isClosed) {
          unawaited(_input.close());
        }
      },
      cancelOnError: true,
    );
  }

  final RawSecureSocket _socket;
  final RawSocket _rawSocket;
  late final StreamSubscription<RawSocketEvent> _sub;
  final StreamController<Uint8List> _input = StreamController<Uint8List>();
  final Completer<void> _done = Completer<void>();
  final List<Uint8List> _writeQueue = [];
  int _writeOffset = 0;
  Completer<void>? _flushWaiter;
  bool _destroyed = false;

  void _onEvent(RawSocketEvent event) {
    switch (event) {
      case RawSocketEvent.read:
        while (!_destroyed) {
          final data = _socket.read();
          if (data == null || data.isEmpty) {
            break;
          }
          if (!_input.isClosed) {
            _input.add(data);
          }
        }
      case RawSocketEvent.write:
        _drainWrites();
      case RawSocketEvent.readClosed:
      case RawSocketEvent.closed:
        if (!_input.isClosed) {
          unawaited(_input.close());
        }
        if (!_done.isCompleted) {
          _done.complete();
        }
        _failFlushers(StateError('the connection is closed'));
    }
  }

  void _drainWrites() {
    try {
      while (_writeQueue.isNotEmpty && !_destroyed) {
        final head = _writeQueue.first;
        final written = _socket.write(head, _writeOffset);
        if (written == 0) {
          _socket.writeEventsEnabled = true;
          return;
        }
        _writeOffset += written;
        if (_writeOffset >= head.length) {
          _writeQueue.removeAt(0);
          _writeOffset = 0;
        }
      }
      if (_writeQueue.isEmpty) {
        final waiter = _flushWaiter;
        if (waiter != null && !waiter.isCompleted) {
          _flushWaiter = null;
          waiter.complete();
        }
      }
    } on IOException catch (e) {
      _failFlushers(e);
      destroy();
    } on StateError catch (e) {
      _failFlushers(e);
      destroy();
    }
  }

  void _failFlushers(Object error) {
    final waiter = _flushWaiter;
    if (waiter != null && !waiter.isCompleted) {
      _flushWaiter = null;
      waiter.completeError(error);
    }
  }

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void add(Uint8List bytes) {
    if (_destroyed) {
      throw StateError('the connection is closed');
    }
    if (bytes.isEmpty) {
      return;
    }
    _writeQueue.add(bytes);
    _drainWrites();
  }

  @override
  Future<void> flush() {
    if (_destroyed) {
      return Future<void>.error(StateError('the connection is closed'));
    }
    _drainWrites();
    if (_writeQueue.isEmpty) {
      return Future<void>.value();
    }
    _socket.writeEventsEnabled = true;
    return (_flushWaiter ??= Completer<void>()).future;
  }

  static const Duration _forceCloseLimit = Duration(milliseconds: 250);

  @override
  void destroy() {
    if (_destroyed) {
      return;
    }
    _destroyed = true;
    unawaited(_sub.cancel());
    // Close the TLS socket so a queued GOAWAY can flush, and bound teardown with a short timer
    // that forces the underlying RawSocket closed if a silent peer stalls TLS close_notify.
    final forceTimer = Timer(_forceCloseLimit, () {
      unawaited(_rawSocket.close().then<void>((_) {}, onError: (Object _) {}));
    });
    unawaited(
      _socket
          .close()
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(forceTimer.cancel),
    );
    _failFlushers(StateError('the connection is closed'));
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
    if (!_done.isCompleted) {
      _done.complete();
    }
  }
}

/// RFC 9113 + RFC 8441 single-stream HTTP/2 Extended CONNECT client for WebSocket over TLS (`wss`).
abstract final class Http2WebSocket {
  static const List<int> _clientPreface = [
    0x50,
    0x52,
    0x49,
    0x20,
    0x2a,
    0x20,
    0x48,
    0x54,
    0x54,
    0x50,
    0x2f,
    0x32,
    0x2e,
    0x30,
    0x0d,
    0x0a,
    0x0d,
    0x0a,
    0x53,
    0x4d,
    0x0d,
    0x0a,
    0x0d,
    0x0a,
  ];

  // HTTP/2 frame types (RFC 9113 section 6).
  static const int _frameData = 0x0;
  static const int _frameHeaders = 0x1;
  static const int _framePriority = 0x2;
  static const int _frameRstStream = 0x3;
  static const int _frameSettings = 0x4;
  static const int _framePushPromise = 0x5;
  static const int _framePing = 0x6;
  static const int _frameGoAway = 0x7;
  static const int _frameWindowUpdate = 0x8;
  static const int _frameContinuation = 0x9;

  // HTTP/2 flags.
  static const int _flagEndStream = 0x1;
  static const int _flagAck = 0x1;
  static const int _flagEndHeaders = 0x4;
  static const int _flagPadded = 0x8;
  static const int _flagPriority = 0x20;

  // HTTP/2 settings identifiers (RFC 9113 section 6.5.2, RFC 8441 section 3).
  static const int _settingsEnablePush = 0x02;
  static const int _settingsInitialWindowSize = 0x04;
  static const int _settingsMaxFrameSize = 0x05;
  static const int _settingsEnableConnectProtocol = 0x08;

  // HTTP/2 error codes (RFC 9113 section 7).
  static const int _errorNoError = 0x0;
  static const int _errorProtocolError = 0x1;
  static const int _errorFlowControlError = 0x3;
  static const int _errorFrameSizeError = 0x6;
  static const int _errorCompressionError = 0x9;
  static const int _errorEnhanceYourCalm = 0xB;

  static const int _localMaxFrameSize = 16384;
  static const int _defaultInitialWindow = 65535;
  static const int _receiveWindow = 1024 * 1024;
  static const int _windowReplenishThreshold = 512 * 1024;
  static const int _maxHeaderBlockBytes = 64 * 1024;
  static const int _maxWindow = 0x7FFFFFFF;
  static const int _maxPendingControlWrites = 64;
  static const Duration _goAwayFlushLimit = Duration(milliseconds: 250);

  static const Set<String> _forbiddenConnectionHeaders = {
    'connection',
    'keep-alive',
    'proxy-connection',
    'transfer-encoding',
    'upgrade',
  };

  /// Performs an RFC 8441 Extended CONNECT WebSocket handshake over [transport].
  ///
  /// Returns `null` ONLY when the peer legitimately does not advertise
  /// `SETTINGS_ENABLE_CONNECT_PROTOCOL = 1` (absent or `0`), allowing the caller to fall back to
  /// HTTP/1.1. Every protocol violation, refused HTTP status, or transport error throws
  /// [WebSocketConnectException].
  static Future<(ByteChannel, String?)?> connectTransport({
    required Http2Transport transport,
    required Uri url,
    required List<String> protocols,
    int initialReceiveWindow = _receiveWindow,
  }) async {
    final conn = _Http2Connection(
      transport,
      initialReceiveWindow: initialReceiveWindow,
    );
    var handoff = false;
    try {
      // 1. Send connection preface, initial SETTINGS, and connection WINDOW_UPDATE.
      final prefaceOut = BytesBuilder(copy: false)
        ..add(_clientPreface)
        ..add(
          _encodeSettings([
            (_settingsEnablePush, 0),
            (_settingsInitialWindowSize, initialReceiveWindow),
          ]),
        );
      if (initialReceiveWindow > _defaultInitialWindow) {
        prefaceOut.add(
          _encodeWindowUpdate(0, initialReceiveWindow - _defaultInitialWindow),
        );
      }
      await conn.writeAndFlush(prefaceOut.takeBytes());

      // 2. Read the peer's initial SETTINGS frame (RFC 9113 section 3.4).
      final firstFrame = await conn.readFrame();
      if (firstFrame == null) {
        throw const WebSocketConnectException(
          'the HTTP/2 connection ended before the server SETTINGS frame',
        );
      }
      if (firstFrame.type != _frameSettings ||
          (firstFrame.flags & _flagAck) != 0 ||
          firstFrame.streamId != 0) {
        await conn.sendGoAwayAndFlush(_errorProtocolError);
        throw const WebSocketConnectException(
          'the HTTP/2 server did not send an initial SETTINGS frame',
        );
      }
      final enableConnect = await _applySettings(conn, firstFrame.payload);
      await conn.writeAndFlush(
        _encodeFrame(_frameSettings, _flagAck, 0, const []),
      );

      // If the peer does not advertise SETTINGS_ENABLE_CONNECT_PROTOCOL = 1, signal clean fallback.
      if (!enableConnect) {
        await conn.sendGoAwayAndFlush(_errorNoError);
        return null;
      }

      // 3. Send RFC 8441 Extended CONNECT HEADERS on stream 1 (END_HEADERS, no END_STREAM).
      final authority = _authority(url);
      final path = url.path.isEmpty ? '/' : url.path;
      final headerBlock = HpackEncoder.encode([
        (':method', 'CONNECT'),
        (':protocol', 'websocket'),
        (':scheme', 'https'),
        (':authority', authority),
        (':path', path),
        ('sec-websocket-version', '13'),
        ('sec-websocket-protocol', protocols.join(', ')),
      ]);
      if (headerBlock.length > conn.peerMaxFrameSize) {
        await conn.sendGoAwayAndFlush(_errorFrameSizeError);
        throw const WebSocketConnectException(
          'the HTTP/2 CONNECT header block exceeds the peer max frame size',
        );
      }
      await conn.writeAndFlush(
        _encodeFrame(_frameHeaders, _flagEndHeaders, 1, headerBlock),
      );

      // 4. Read response HEADERS (+ any CONTINUATION) on stream 1.
      final decoder = HpackDecoder();
      while (true) {
        final frame = await conn.readFrame();
        if (frame == null) {
          throw const WebSocketConnectException(
            'the HTTP/2 connection ended before the CONNECT response',
          );
        }
        await _validateFrameEnvelope(conn, frame);

        if (frame.streamId == 0) {
          final keepGoing = await _handleStreamZeroControl(
            conn,
            frame,
            inHandshake: true,
          );
          if (!keepGoing) {
            throw const WebSocketConnectException(
              'the HTTP/2 server sent GOAWAY during the handshake',
            );
          }
          continue;
        }

        if (frame.streamId != 1) {
          continue;
        }
        if (frame.type == _frameRstStream) {
          throw const WebSocketConnectException(
            'the HTTP/2 server reset the CONNECT stream',
          );
        }
        if (frame.type == _frameWindowUpdate) {
          await _applyWindowUpdate(conn, frame);
          continue;
        }
        if (frame.type == _framePriority) {
          continue;
        }
        if (frame.type != _frameHeaders) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'unexpected HTTP/2 frame on stream 1 before response HEADERS',
          );
        }

        final endStream = (frame.flags & _flagEndStream) != 0;
        final headerFragment = _extractHeaderFragment(frame);
        if (headerFragment == null) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'malformed HTTP/2 HEADERS padding or priority section',
          );
        }
        final headerBytes = BytesBuilder(copy: false)..add(headerFragment);
        var endHeaders = (frame.flags & _flagEndHeaders) != 0;
        while (!endHeaders) {
          final cont = await conn.readFrame();
          if (cont == null ||
              cont.type != _frameContinuation ||
              cont.streamId != 1) {
            await conn.sendGoAwayAndFlush(_errorProtocolError);
            throw const WebSocketConnectException(
              'invalid HTTP/2 CONTINUATION sequence',
            );
          }
          if (headerBytes.length + cont.payload.length > _maxHeaderBlockBytes) {
            await conn.sendGoAwayAndFlush(_errorEnhanceYourCalm);
            throw const WebSocketConnectException(
              'the HTTP/2 response header block exceeded the size limit',
            );
          }
          headerBytes.add(cont.payload);
          endHeaders = (cont.flags & _flagEndHeaders) != 0;
        }

        final List<(String, String)> decoded;
        try {
          decoded = decoder.decode(headerBytes.takeBytes());
        } on HpackException catch (e) {
          await conn.sendGoAwayAndFlush(_errorCompressionError);
          throw WebSocketConnectException(
            'invalid HPACK in HTTP/2 response: ${e.message}',
          );
        }

        final (status, headersMap) = await _parseResponseHeaders(conn, decoded);
        if (status >= 100 && status < 200 && status != 101 && !endStream) {
          continue;
        }

        final protocol = WebSocketUpgrade.judgeHttp2(
          status: status,
          header: (name) => headersMap[name],
        );

        final channel = _Http2StreamChannel(conn, remoteEnded: endStream);
        handoff = true;
        return (channel, protocol);
      }
    } on IOException catch (e) {
      throw WebSocketConnectException('the HTTP/2 exchange failed: $e');
    } on StateError catch (e) {
      throw WebSocketConnectException(
        'the HTTP/2 exchange failed: ${e.message}',
      );
    } finally {
      if (!handoff) {
        conn.destroy();
      }
    }
  }

  static String _authority(Uri url) {
    final host = url.host.contains(':') ? '[${url.host}]' : url.host;
    return url.hasPort && url.port != 443 ? '$host:${url.port}' : host;
  }

  /// Enforces RFC 9113 stream-id and payload-length invariants uniformly across both handshake
  /// and active phases.
  static Future<void> _validateFrameEnvelope(
    _Http2Connection conn,
    _H2Frame frame,
  ) async {
    switch (frame.type) {
      case _frameData:
      case _frameHeaders:
      case _frameRstStream:
      case _framePushPromise:
      case _frameContinuation:
        if (frame.streamId == 0) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 stream-scoped frame received on stream 0',
          );
        }
        if (frame.type == _framePushPromise) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'the HTTP/2 server sent PUSH_PROMISE despite ENABLE_PUSH = 0',
          );
        }
        if (frame.type == _frameContinuation) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'unexpected HTTP/2 CONTINUATION frame outside header block',
          );
        }
        if (frame.streamId != 1) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'unexpected HTTP/2 frame on unknown non-zero stream',
          );
        }
        if (frame.type == _frameRstStream && frame.payload.length != 4) {
          await conn.sendGoAwayAndFlush(_errorFrameSizeError);
          throw const WebSocketConnectException(
            'invalid HTTP/2 RST_STREAM length',
          );
        }
      case _framePriority:
        if (frame.streamId == 0) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 PRIORITY frame received on stream 0',
          );
        }
        if (frame.payload.length != 5) {
          await conn.sendGoAwayAndFlush(_errorFrameSizeError);
          throw const WebSocketConnectException(
            'invalid HTTP/2 PRIORITY length',
          );
        }
      case _frameSettings:
        if (frame.streamId != 0) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 SETTINGS frame received on non-zero stream',
          );
        }
        if ((frame.flags & _flagAck) != 0 && frame.payload.isNotEmpty) {
          await conn.sendGoAwayAndFlush(_errorFrameSizeError);
          throw const WebSocketConnectException(
            'HTTP/2 SETTINGS ACK has non-empty payload',
          );
        }
      case _framePing:
        if (frame.streamId != 0) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 PING frame received on non-zero stream',
          );
        }
        if (frame.payload.length != 8) {
          await conn.sendGoAwayAndFlush(_errorFrameSizeError);
          throw const WebSocketConnectException('invalid HTTP/2 PING length');
        }
      case _frameGoAway:
        if (frame.streamId != 0) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 GOAWAY frame received on non-zero stream',
          );
        }
        if (frame.payload.length < 8) {
          await conn.sendGoAwayAndFlush(_errorFrameSizeError);
          throw const WebSocketConnectException('invalid HTTP/2 GOAWAY length');
        }
      case _frameWindowUpdate:
        if (frame.payload.length != 4) {
          await conn.sendGoAwayAndFlush(_errorFrameSizeError);
          throw const WebSocketConnectException(
            'invalid HTTP/2 WINDOW_UPDATE length',
          );
        }
        if (frame.streamId != 0 && frame.streamId != 1) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 WINDOW_UPDATE received on unknown non-zero stream',
          );
        }
      default:
        // Unknown extension frame types are ignored per RFC 9113 section 4.1.
        break;
    }
  }

  static Future<bool> _applySettings(
    _Http2Connection conn,
    Uint8List payload,
  ) async {
    if (payload.length % 6 != 0) {
      await conn.sendGoAwayAndFlush(_errorFrameSizeError);
      throw const WebSocketConnectException(
        'malformed HTTP/2 SETTINGS frame length',
      );
    }
    var enableConnect = conn.peerEnableConnectProtocol;
    for (var i = 0; i < payload.length; i += 6) {
      final id = (payload[i] << 8) | payload[i + 1];
      final value =
          (payload[i + 2] << 24) |
          (payload[i + 3] << 16) |
          (payload[i + 4] << 8) |
          payload[i + 5];
      switch (id) {
        case _settingsEnablePush:
          // RFC 9113 section 6.5.2: a server MUST NOT send ENABLE_PUSH = 1 (or any value != 0).
          if (value != 0) {
            await conn.sendGoAwayAndFlush(_errorProtocolError);
            throw const WebSocketConnectException(
              'invalid HTTP/2 SETTINGS_ENABLE_PUSH from server',
            );
          }
        case _settingsInitialWindowSize:
          if (value > _maxWindow) {
            await conn.sendGoAwayAndFlush(_errorFlowControlError);
            throw const WebSocketConnectException(
              'invalid HTTP/2 SETTINGS_INITIAL_WINDOW_SIZE',
            );
          }
          final delta = value - conn.peerInitialWindowSize;
          conn
            ..peerInitialWindowSize = value
            ..streamSendWindow += delta;
          if (conn.streamSendWindow > _maxWindow) {
            await conn.sendGoAwayAndFlush(_errorFlowControlError);
            throw const WebSocketConnectException(
              'HTTP/2 stream send window overflow',
            );
          }
        case _settingsMaxFrameSize:
          if (value < 16384 || value > 16777215) {
            await conn.sendGoAwayAndFlush(_errorProtocolError);
            throw const WebSocketConnectException(
              'invalid HTTP/2 SETTINGS_MAX_FRAME_SIZE',
            );
          }
          conn.peerMaxFrameSize = value;
        case _settingsEnableConnectProtocol:
          if (value != 0 && value != 1) {
            await conn.sendGoAwayAndFlush(_errorProtocolError);
            throw const WebSocketConnectException(
              'invalid SETTINGS_ENABLE_CONNECT_PROTOCOL value (RFC 8441 section 3)',
            );
          }
          // RFC 8441 section 3: once enabled (1), a peer MUST NOT revert to 0.
          if (conn.peerEnableConnectProtocol && value == 0) {
            await conn.sendGoAwayAndFlush(_errorProtocolError);
            throw const WebSocketConnectException(
              'SETTINGS_ENABLE_CONNECT_PROTOCOL cannot transition from 1 to 0 (RFC 8441 section 3)',
            );
          }
          enableConnect = value == 1;
          conn.peerEnableConnectProtocol = enableConnect;
        default:
          break;
      }
    }
    return enableConnect;
  }

  /// Handles stream-0 control frames uniformly. Returns `false` if the connection should end.
  static Future<bool> _handleStreamZeroControl(
    _Http2Connection conn,
    _H2Frame frame, {
    required bool inHandshake,
  }) async {
    switch (frame.type) {
      case _frameSettings:
        if ((frame.flags & _flagAck) == 0) {
          await _applySettings(conn, frame.payload);
          conn.enqueueControl(
            _encodeFrame(_frameSettings, _flagAck, 0, const []),
          );
        }
        return true;
      case _framePing:
        if ((frame.flags & _flagAck) == 0) {
          conn.enqueueControl(
            _encodeFrame(_framePing, _flagAck, 0, frame.payload),
          );
        }
        return true;
      case _frameWindowUpdate:
        await _applyWindowUpdate(conn, frame);
        return true;
      case _frameGoAway:
        if (inHandshake) {
          return false;
        }
        final lastStreamId =
            ((frame.payload[0] & 0x7F) << 24) |
            (frame.payload[1] << 16) |
            (frame.payload[2] << 8) |
            frame.payload[3];
        final errorCode =
            (frame.payload[4] << 24) |
            (frame.payload[5] << 16) |
            (frame.payload[6] << 8) |
            frame.payload[7];
        // RFC 9113 section 6.8: NO_ERROR with last_stream_id >= 1 leaves stream 1 alive.
        return errorCode == _errorNoError && lastStreamId >= 1;
      default:
        return true;
    }
  }

  static Future<void> _applyWindowUpdate(
    _Http2Connection conn,
    _H2Frame frame,
  ) async {
    final inc =
        ((frame.payload[0] & 0x7F) << 24) |
        (frame.payload[1] << 16) |
        (frame.payload[2] << 8) |
        frame.payload[3];
    if (inc == 0) {
      await conn.sendGoAwayAndFlush(_errorProtocolError);
      throw const WebSocketConnectException(
        'HTTP/2 WINDOW_UPDATE increment must be non-zero',
      );
    }
    if (frame.streamId == 0) {
      if (conn.connSendWindow + inc > _maxWindow) {
        await conn.sendGoAwayAndFlush(_errorFlowControlError);
        throw const WebSocketConnectException(
          'HTTP/2 connection send window overflow',
        );
      }
      conn.connSendWindow += inc;
    } else if (frame.streamId == 1) {
      if (conn.streamSendWindow + inc > _maxWindow) {
        await conn.sendGoAwayAndFlush(_errorFlowControlError);
        throw const WebSocketConnectException(
          'HTTP/2 stream send window overflow',
        );
      }
      conn.streamSendWindow += inc;
    }
  }

  static Uint8List? _extractHeaderFragment(_H2Frame frame) {
    final payload = frame.payload;
    var offset = 0;
    var end = payload.length;
    if ((frame.flags & _flagPadded) != 0) {
      if (payload.isEmpty) {
        return null;
      }
      final padLen = payload[offset++];
      if (offset + padLen > end) {
        return null;
      }
      end -= padLen;
    }
    if ((frame.flags & _flagPriority) != 0) {
      if (offset + 5 > end) {
        return null;
      }
      offset += 5;
    }
    return Uint8List.sublistView(payload, offset, end);
  }

  static bool _isValidHeaderName(String name) {
    if (name.isEmpty) {
      return false;
    }
    final start = name.startsWith(':') ? 1 : 0;
    if (start == name.length) {
      return false;
    }
    for (var i = start; i < name.length; i++) {
      final c = name.codeUnitAt(i);
      // RFC 9113 section 8.2.1: lowercase tchar only (no uppercase, no ':', no CTL/whitespace).
      final isLower = c >= 0x61 && c <= 0x7A;
      final isDigit = c >= 0x30 && c <= 0x39;
      final isPunct =
          c == 0x21 ||
          c == 0x23 ||
          c == 0x24 ||
          c == 0x25 ||
          c == 0x26 ||
          c == 0x27 ||
          c == 0x2A ||
          c == 0x2B ||
          c == 0x2D ||
          c == 0x2E ||
          c == 0x5E ||
          c == 0x5F ||
          c == 0x60 ||
          c == 0x7C ||
          c == 0x7E;
      if (!isLower && !isDigit && !isPunct) {
        return false;
      }
    }
    return true;
  }

  static bool _isValidHeaderValue(String value) {
    if (value.isNotEmpty) {
      final first = value.codeUnitAt(0);
      final last = value.codeUnitAt(value.length - 1);
      if (first == 0x20 || first == 0x09 || last == 0x20 || last == 0x09) {
        return false;
      }
    }
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      // RFC 9113 section 8.2.1: NUL, CR, LF forbidden.
      if (c == 0x00 || c == 0x0A || c == 0x0D) {
        return false;
      }
    }
    return true;
  }

  static Future<(int, Map<String, List<String>>)> _parseResponseHeaders(
    _Http2Connection conn,
    List<(String, String)> decoded,
  ) async {
    int? status;
    var sawRegular = false;
    final headers = <String, List<String>>{};
    for (final (name, value) in decoded) {
      if (!_isValidHeaderName(name) || !_isValidHeaderValue(value)) {
        await conn.sendGoAwayAndFlush(_errorProtocolError);
        throw const WebSocketConnectException(
          'invalid HTTP/2 response header name or value (RFC 9113 section 8.2.1)',
        );
      }
      if (name.startsWith(':')) {
        if (sawRegular) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'HTTP/2 pseudo-header after regular header',
          );
        }
        if (name != ':status' || status != null) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'invalid or duplicate HTTP/2 response pseudo-header',
          );
        }
        if (value.length != 3) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'invalid HTTP/2 :status header',
          );
        }
        final parsed = int.tryParse(value);
        if (parsed == null || parsed < 100 || parsed > 999) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'invalid HTTP/2 :status header',
          );
        }
        status = parsed;
      } else {
        sawRegular = true;
        if (_forbiddenConnectionHeaders.contains(name)) {
          await conn.sendGoAwayAndFlush(_errorProtocolError);
          throw const WebSocketConnectException(
            'connection-specific header forbidden in HTTP/2 response',
          );
        }
        (headers[name] ??= []).add(value);
      }
    }
    if (status == null) {
      await conn.sendGoAwayAndFlush(_errorProtocolError);
      throw const WebSocketConnectException(
        'HTTP/2 response is missing :status',
      );
    }
    return (status, headers);
  }

  static Uint8List _encodeFrame(
    int type,
    int flags,
    int streamId,
    List<int> payload,
  ) {
    final len = payload.length;
    final out = Uint8List(9 + len)
      ..[0] = (len >> 16) & 0xFF
      ..[1] = (len >> 8) & 0xFF
      ..[2] = len & 0xFF
      ..[3] = type
      ..[4] = flags
      ..[5] = (streamId >> 24) & 0x7F
      ..[6] = (streamId >> 16) & 0xFF
      ..[7] = (streamId >> 8) & 0xFF
      ..[8] = streamId & 0xFF;
    if (len > 0) {
      out.setRange(9, 9 + len, payload);
    }
    return out;
  }

  static Uint8List _encodeSettings(List<(int, int)> settings) {
    final payload = Uint8List(settings.length * 6);
    var offset = 0;
    for (final (id, value) in settings) {
      payload[offset++] = (id >> 8) & 0xFF;
      payload[offset++] = id & 0xFF;
      payload[offset++] = (value >> 24) & 0xFF;
      payload[offset++] = (value >> 16) & 0xFF;
      payload[offset++] = (value >> 8) & 0xFF;
      payload[offset++] = value & 0xFF;
    }
    return _encodeFrame(_frameSettings, 0, 0, payload);
  }

  static Uint8List _encodeWindowUpdate(int streamId, int increment) {
    final payload = Uint8List(4)
      ..[0] = (increment >> 24) & 0x7F
      ..[1] = (increment >> 16) & 0xFF
      ..[2] = (increment >> 8) & 0xFF
      ..[3] = increment & 0xFF;
    return _encodeFrame(_frameWindowUpdate, 0, streamId, payload);
  }
}

final class _H2Frame {
  const _H2Frame(this.type, this.flags, this.streamId, this.payload);

  final int type;
  final int flags;
  final int streamId;
  final Uint8List payload;
}

/// Manages raw HTTP/2 frame reading, a single serialized write queue, and flow-control state over
/// an [Http2Transport].
final class _Http2Connection {
  _Http2Connection(
    this.transport, {
    int initialReceiveWindow = Http2WebSocket._receiveWindow,
  }) : connRecvWindow = initialReceiveWindow,
       streamRecvWindow = initialReceiveWindow {
    _sub = transport.input.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
    // Observe transport.done so async write/reset failures never escape to the zone.
    unawaited(transport.done.then<void>((_) => _onDone(), onError: _onError));
  }

  final Http2Transport transport;
  late final StreamSubscription<Uint8List> _sub;
  final BytesBuilder _buf = BytesBuilder(copy: false);
  Completer<void>? _readWaiter;
  Object? _readError;
  bool _readDone = false;
  bool _closing = false;
  bool _goAwaySent = false;
  bool _destroyed = false;

  Future<void> _writeTail = Future<void>.value();
  int _pendingControlWrites = 0;

  int peerMaxFrameSize = Http2WebSocket._localMaxFrameSize;
  int peerInitialWindowSize = Http2WebSocket._defaultInitialWindow;
  bool peerEnableConnectProtocol = false;
  int connSendWindow = Http2WebSocket._defaultInitialWindow;
  int streamSendWindow = Http2WebSocket._defaultInitialWindow;
  int connRecvWindow;
  int streamRecvWindow;

  void Function()? onTransportFailed;

  void _onData(Uint8List chunk) {
    if (_closing || _destroyed) {
      return;
    }
    _buf.add(chunk);
    _wakeReader();
  }

  void _onError(Object error) {
    _readError ??= error;
    _readDone = true;
    _wakeReader();
    onTransportFailed?.call();
  }

  void _onDone() {
    _readDone = true;
    _wakeReader();
  }

  void _wakeReader() {
    final w = _readWaiter;
    if (w != null && !w.isCompleted) {
      _readWaiter = null;
      w.complete();
    }
  }

  Future<Uint8List?> _readExact(int count) async {
    while (_buf.length < count) {
      final err = _readError;
      if (err != null) {
        if (err is Exception) {
          throw err;
        }
        if (err is Error) {
          throw err;
        }
        throw WebSocketConnectException('the HTTP/2 connection failed: $err');
      }
      if (_readDone) {
        return null;
      }
      _readWaiter = Completer<void>();
      await _readWaiter!.future;
    }
    final all = _buf.takeBytes();
    final result = Uint8List.sublistView(all, 0, count);
    if (all.length > count) {
      _buf.add(Uint8List.sublistView(all, count));
    }
    return result;
  }

  Future<_H2Frame?> readFrame() async {
    final header = await _readExact(9);
    if (header == null) {
      return null;
    }
    final length = (header[0] << 16) | (header[1] << 8) | header[2];
    final type = header[3];
    final flags = header[4];
    final streamId =
        ((header[5] & 0x7F) << 24) |
        (header[6] << 16) |
        (header[7] << 8) |
        header[8];
    // Enforce our advertised 16,384 B SETTINGS_MAX_FRAME_SIZE on ALL frames including DATA.
    if (length > Http2WebSocket._localMaxFrameSize) {
      await sendGoAwayAndFlush(Http2WebSocket._errorFrameSizeError);
      throw const WebSocketConnectException(
        'HTTP/2 frame exceeded local SETTINGS_MAX_FRAME_SIZE',
      );
    }
    final payload = length == 0 ? Uint8List(0) : await _readExact(length);
    if (payload == null) {
      return null;
    }
    return _H2Frame(type, flags, streamId, payload);
  }

  /// Serializes all transport writes so control frames never collide with an in-flight `flush()`.
  Future<void> writeAndFlush(Uint8List bytes) {
    final next = _writeTail.then((_) {
      if (_destroyed) {
        throw StateError('the connection is closed');
      }
      transport.add(bytes);
      return transport.flush();
    });
    _writeTail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Enqueues a control frame (`PING ACK`, `SETTINGS ACK`, `WINDOW_UPDATE`) on the serialized
  /// write queue, enforcing a cap on pending control writes.
  void enqueueControl(Uint8List bytes) {
    if (_closing || _destroyed) {
      return;
    }
    if (_pendingControlWrites >= Http2WebSocket._maxPendingControlWrites) {
      unawaited(
        sendGoAwayAndFlush(Http2WebSocket._errorEnhanceYourCalm)
            .whenComplete(destroy),
      );
      return;
    }
    _pendingControlWrites++;
    unawaited(
      writeAndFlush(bytes).then<void>(
        (_) {
          _pendingControlWrites--;
        },
        onError: (Object _) {
          _pendingControlWrites--;
          destroy();
        },
      ),
    );
  }

  Future<void> sendGoAwayAndFlush(int errorCode) async {
    if (_destroyed || _goAwaySent) {
      return;
    }
    _closing = true;
    _goAwaySent = true;
    unawaited(_sub.cancel());
    _readDone = true;
    _wakeReader();
    final payload = Uint8List(8)
      ..[4] = (errorCode >> 24) & 0xFF
      ..[5] = (errorCode >> 16) & 0xFF
      ..[6] = (errorCode >> 8) & 0xFF
      ..[7] = errorCode & 0xFF;
    try {
      await writeAndFlush(
        Http2WebSocket._encodeFrame(Http2WebSocket._frameGoAway, 0, 0, payload),
      ).timeout(Http2WebSocket._goAwayFlushLimit);
    } on TimeoutException {
      // Blocked writer did not drain GOAWAY within the short bound; caller destroys transport.
    } on IOException {
      // Peer already closed before GOAWAY flushed.
    } on StateError {
      // Transport already closed.
    }
  }

  void destroy() {
    if (_destroyed) {
      return;
    }
    _destroyed = true;
    unawaited(_sub.cancel());
    transport.destroy();
    _readDone = true;
    _wakeReader();
    onTransportFailed?.call();
  }
}

/// Adapts HTTP/2 stream 1 `DATA` frames to [ByteChannel] for [IoWebSocketPort].
final class _Http2StreamChannel implements ByteChannel {
  _Http2StreamChannel(this._conn, {required bool remoteEnded}) {
    _conn.onTransportFailed = _onTransportFailed;
    if (remoteEnded) {
      unawaited(_input.close());
    } else {
      unawaited(_readLoop());
    }
  }

  final _Http2Connection _conn;
  final StreamController<Uint8List> _input = StreamController<Uint8List>();
  final BytesBuilder _pendingWrite = BytesBuilder(copy: false);
  Completer<void>? _windowWaiter;
  int _unackedConnBytes = 0;
  int _unackedStreamBytes = 0;
  bool _destroyed = false;

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  void add(Uint8List bytes) {
    if (_destroyed) {
      throw StateError('the connection is closed');
    }
    _pendingWrite.add(bytes);
  }

  @override
  Future<void> flush() async {
    if (_destroyed) {
      throw StateError('the connection is closed');
    }
    final data = _pendingWrite.takeBytes();
    var offset = 0;
    while (offset < data.length) {
      if (_destroyed) {
        throw StateError('the connection is closed');
      }
      final avail = _conn.connSendWindow < _conn.streamSendWindow
          ? _conn.connSendWindow
          : _conn.streamSendWindow;
      if (avail <= 0) {
        _windowWaiter = Completer<void>();
        await _windowWaiter!.future;
        continue;
      }
      final maxChunk = avail < _conn.peerMaxFrameSize
          ? avail
          : _conn.peerMaxFrameSize;
      final remaining = data.length - offset;
      final chunkLen = remaining < maxChunk ? remaining : maxChunk;
      final chunk = Uint8List.sublistView(data, offset, offset + chunkLen);
      _conn.connSendWindow -= chunkLen;
      _conn.streamSendWindow -= chunkLen;
      await _conn.writeAndFlush(
        Http2WebSocket._encodeFrame(Http2WebSocket._frameData, 0, 1, chunk),
      );
      offset += chunkLen;
    }
  }

  @override
  void destroy() {
    if (_destroyed) {
      return;
    }
    _destroyed = true;
    _failWindowWaiter();
    _conn.destroy();
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
  }

  void _onTransportFailed() {
    _failWindowWaiter();
    if (!_input.isClosed) {
      unawaited(_input.close());
    }
  }

  void _failWindowWaiter() {
    final w = _windowWaiter;
    if (w != null && !w.isCompleted) {
      _windowWaiter = null;
      w.completeError(StateError('the connection is closed'));
    }
  }

  void _wakeWriter() {
    final w = _windowWaiter;
    if (w != null && !w.isCompleted) {
      _windowWaiter = null;
      w.complete();
    }
  }

  Future<void> _readLoop() async {
    var normalEnd = false;
    try {
      while (!_destroyed) {
        final frame = await _conn.readFrame();
        if (frame == null) {
          break;
        }
        await Http2WebSocket._validateFrameEnvelope(_conn, frame);
        if (frame.streamId == 0) {
          final keepGoing = await Http2WebSocket._handleStreamZeroControl(
            _conn,
            frame,
            inHandshake: false,
          );
          if (!keepGoing) {
            break;
          }
          _wakeWriter();
          continue;
        }
        if (frame.streamId != 1) {
          continue;
        }
        switch (frame.type) {
          case Http2WebSocket._frameData:
            final rawLen = frame.payload.length;
            _conn.connRecvWindow -= rawLen;
            _conn.streamRecvWindow -= rawLen;
            if (_conn.connRecvWindow < 0 || _conn.streamRecvWindow < 0) {
              await _conn.sendGoAwayAndFlush(
                Http2WebSocket._errorFlowControlError,
              );
              return;
            }
            final payload = _stripDataPadding(frame);
            if (payload == null) {
              await _conn.sendGoAwayAndFlush(
                Http2WebSocket._errorProtocolError,
              );
              return;
            }
            if (payload.isNotEmpty && !_input.isClosed) {
              _input.add(Uint8List.fromList(payload));
            }
            if (rawLen > 0) {
              _unackedConnBytes += rawLen;
              _unackedStreamBytes += rawLen;
              if (_unackedConnBytes >=
                  Http2WebSocket._windowReplenishThreshold) {
                final inc = _unackedConnBytes;
                _unackedConnBytes = 0;
                _conn.connRecvWindow += inc;
                _conn.enqueueControl(
                  Http2WebSocket._encodeWindowUpdate(0, inc),
                );
              }
              if (_unackedStreamBytes >=
                  Http2WebSocket._windowReplenishThreshold) {
                final inc = _unackedStreamBytes;
                _unackedStreamBytes = 0;
                _conn.streamRecvWindow += inc;
                _conn.enqueueControl(
                  Http2WebSocket._encodeWindowUpdate(1, inc),
                );
              }
            }
            if ((frame.flags & Http2WebSocket._flagEndStream) != 0) {
              // Normal END_STREAM: close input without destroying so IoWebSocketPort can echo its
              // close frame back on stream 1 before calling destroy().
              normalEnd = true;
              if (!_input.isClosed) {
                unawaited(_input.close());
              }
              return;
            }
          case Http2WebSocket._frameWindowUpdate:
            await Http2WebSocket._applyWindowUpdate(_conn, frame);
            _wakeWriter();
          case Http2WebSocket._frameRstStream:
            return;
          case Http2WebSocket._frameHeaders:
            // RFC 8441: an established CONNECT WebSocket stream carries DATA only; HEADERS is a protocol error.
            await _conn.sendGoAwayAndFlush(Http2WebSocket._errorProtocolError);
            return;
          default:
            break;
        }
      }
    } on IOException {
      // Transport failed.
    } on WebSocketConnectException {
      // HTTP/2 protocol violation; GOAWAY already sent.
    } on HpackException {
      // HPACK error.
    } on StateError {
      // Connection already closed.
    } finally {
      if (!normalEnd) {
        destroy();
      }
    }
  }

  static Uint8List? _stripDataPadding(_H2Frame frame) {
    if ((frame.flags & Http2WebSocket._flagPadded) == 0) {
      return frame.payload;
    }
    if (frame.payload.isEmpty) {
      return null;
    }
    final padLen = frame.payload[0];
    if (1 + padLen > frame.payload.length) {
      return null;
    }
    return Uint8List.sublistView(
      frame.payload,
      1,
      frame.payload.length - padLen,
    );
  }
}
