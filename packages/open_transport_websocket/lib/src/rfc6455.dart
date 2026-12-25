import 'dart:convert';
import 'dart:typed_data';

import 'websocket_port.dart';

/// Reads the frames of RFC 6455 section 5 that a server sends to a client.
///
/// Bytes go in with [add] in any chunking; whole messages and control frames come out as
/// [WebSocketEvent]s. A server frame is never masked, no extension is negotiated (so no RSV bit is
/// set), a control frame is final and carries at most 125 bytes, and a message is a start frame
/// and its continuations. A frame that breaks one of these rules is [WebSocketMalformed] and the
/// reader stops. A message whose bytes pass [messageLimit] is [WebSocketTooLarge] and the reader
/// stops: nothing above the limit is buffered.
///
/// A text message is reported as [WebSocketText] when its first frame arrives; its bytes are not
/// kept, because a session message is binary only (OT-SES-900).
final class Rfc6455Reader {
  /// A reader that refuses a message longer than [messageLimit] bytes.
  Rfc6455Reader(this.messageLimit);

  /// The largest message, in bytes, that is reassembled.
  final int messageLimit;
  final BytesBuilder _pending = BytesBuilder(copy: false);
  int? _pendingFirstByte;
  int _needed = 0;
  BytesBuilder? _message;
  int _messageLength = 0;
  bool _discardingText = false;
  bool _stopped = false;

  /// Whether a malformed frame, an oversized message or a close frame ended the reader.
  bool get stopped => _stopped;

  /// Whether bytes of a data message have arrived that has not yet arrived whole.
  bool get hasIncompleteMessage =>
      !_stopped &&
      (_message != null ||
          (_pendingFirstByte != null && (_pendingFirstByte! & 0x0F) < 0x8));

  /// Adds [chunk] and returns the events it completes, in order.
  ///
  /// Bytes wait unparsed until the frame they belong to is complete, so a large frame is copied
  /// once, not once per chunk.
  List<WebSocketEvent> add(Uint8List chunk) {
    final events = <WebSocketEvent>[];
    if (_stopped || chunk.isEmpty) {
      return events;
    }
    if (_pending.isEmpty) {
      _pendingFirstByte = chunk[0];
    }
    _pending.add(chunk);
    if (_pending.length < _needed) {
      return events;
    }
    final buffer = _pending.takeBytes();
    _pendingFirstByte = null;
    var offset = 0;
    _needed = 0;
    while (!_stopped) {
      final consumed = _next(Uint8List.sublistView(buffer, offset), events);
      if (consumed == 0) {
        break;
      }
      offset += consumed;
    }
    if (!_stopped && offset < buffer.length) {
      _pendingFirstByte = buffer[offset];
      _pending.add(Uint8List.sublistView(buffer, offset));
    }
    return events;
  }

  /// Reads one frame from the start of [input]; 0 when the frame is not complete yet, with the
  /// length it needs in [_needed].
  int _next(Uint8List input, List<WebSocketEvent> events) {
    if (input.length < 2) {
      return _wait(2);
    }
    final first = input[0];
    final second = input[1];
    final fin = first & 0x80 != 0;
    final opcode = first & 0x0F;
    if (first & 0x70 != 0 || second & 0x80 != 0) {
      return _stop(events, const WebSocketMalformed());
    }
    var length = second & 0x7F;
    var header = 2;
    if (length == 126) {
      if (input.length < 4) {
        return _wait(4);
      }
      length = (input[2] << 8) | input[3];
      header = 4;
      if (length < 126) {
        return _stop(events, const WebSocketMalformed());
      }
    } else if (length == 127) {
      if (input.length < 10) {
        return _wait(10);
      }
      if (input[2] & 0x80 != 0) {
        return _stop(events, const WebSocketMalformed());
      }
      var wide = 0;
      for (var i = 2; i < 10; i++) {
        if (wide > (messageLimit >> 8)) {
          return _stop(events, const WebSocketTooLarge());
        }
        wide = (wide << 8) | input[i];
      }
      length = wide;
      header = 10;
      if (length <= 0xFFFF) {
        return _stop(events, const WebSocketMalformed());
      }
    }
    final control = opcode >= 0x8;
    if (control && (!fin || length > 125)) {
      return _stop(events, const WebSocketMalformed());
    }
    if (!control && _messageLength + length > messageLimit) {
      return _stop(events, const WebSocketTooLarge());
    }
    if (input.length < header + length) {
      return _wait(header + length);
    }
    final payload = Uint8List.sublistView(input, header, header + length);
    switch (opcode) {
      case 0x0:
        if (_message == null && !_discardingText) {
          return _stop(events, const WebSocketMalformed());
        }
        _append(payload, fin, events);
      case 0x1:
        if (_message != null || _discardingText) {
          return _stop(events, const WebSocketMalformed());
        }
        events.add(const WebSocketText());
        _discardingText = !fin;
      case 0x2:
        if (_message != null || _discardingText) {
          return _stop(events, const WebSocketMalformed());
        }
        _message = BytesBuilder();
        _messageLength = 0;
        _append(payload, fin, events);
      case 0x8:
        _stopped = true;
        events.add(_close(payload));
      case 0x9:
        events.add(WebSocketPing(Uint8List.fromList(payload)));
      case 0xA:
        events.add(const WebSocketPong());
      default:
        return _stop(events, const WebSocketMalformed());
    }
    return header + length;
  }

  void _append(Uint8List payload, bool fin, List<WebSocketEvent> events) {
    if (_discardingText) {
      _discardingText = !fin;
      return;
    }
    final message = _message!..add(payload);
    _messageLength += payload.length;
    if (fin) {
      events.add(WebSocketBinary(message.takeBytes()));
      _message = null;
      _messageLength = 0;
    }
  }

  int _wait(int needed) {
    _needed = needed;
    return 0;
  }

  int _stop(List<WebSocketEvent> events, WebSocketEvent event) {
    _stopped = true;
    events.add(event);
    return 0;
  }

  static WebSocketEvent _close(Uint8List payload) {
    if (payload.isEmpty) {
      return const WebSocketClosed(null, '');
    }
    if (payload.length == 1) {
      return const WebSocketMalformed();
    }
    final code = (payload[0] << 8) | payload[1];
    final String reason;
    try {
      reason = utf8.decode(Uint8List.sublistView(payload, 2));
    } on FormatException {
      return const WebSocketMalformed();
    }
    return WebSocketClosed(code, reason);
  }
}

/// Writes the frames of RFC 6455 section 5 that a client sends: final, unfragmented, and masked
/// with a fresh key for each frame.
abstract final class Rfc6455Writer {
  /// A binary message holding [payload].
  static Uint8List binary(Uint8List payload, Uint8List mask) =>
      _frame(0x2, payload, mask);

  /// A pong that echoes [payload], the payload of the ping it answers.
  static Uint8List pong(Uint8List payload, Uint8List mask) =>
      _frame(0xA, payload, mask);

  /// A close frame. A null [code] is a close frame with no payload: no status code and no reason
  /// (OT-SES-940). [reason] is ignored then.
  static Uint8List close(int? code, String reason, Uint8List mask) {
    if (code == null) {
      return _frame(0x8, Uint8List(0), mask);
    }
    final text = utf8.encode(reason);
    if (text.length > 123) {
      throw ArgumentError.value(
        reason,
        'reason',
        'a close reason is at most 123 bytes',
      );
    }
    final payload = Uint8List(2 + text.length)
      ..[0] = code >> 8
      ..[1] = code & 0xFF
      ..setRange(2, 2 + text.length, text);
    return _frame(0x8, payload, mask);
  }

  static Uint8List _frame(int opcode, Uint8List payload, Uint8List mask) {
    if (mask.length != 4) {
      throw ArgumentError.value(mask.length, 'mask', 'a mask is 4 bytes');
    }
    final length = payload.length;
    final header = length < 126
        ? 2
        : length <= 0xFFFF
        ? 4
        : 10;
    final out = Uint8List(header + 4 + length)..[0] = 0x80 | opcode;
    if (header == 2) {
      out[1] = 0x80 | length;
    } else if (header == 4) {
      out
        ..[1] = 0x80 | 126
        ..[2] = length >> 8
        ..[3] = length & 0xFF;
    } else {
      out[1] = 0x80 | 127;
      var rest = length;
      for (var i = 9; i >= 2; i--) {
        out[i] = rest & 0xFF;
        rest >>= 8;
      }
    }
    out.setRange(header, header + 4, mask);
    final start = header + 4;
    for (var i = 0; i < length; i++) {
      out[start + i] = payload[i] ^ mask[i & 3];
    }
    return out;
  }
}
