import 'dart:typed_data';

import 'session_codec_kind.dart';
import 'session_limits.dart';

/// The walk of OT-SES-354: how many values the token stream of a message payload opens, counted from the bytes without
/// building any of them, and the charge of OT-SES-353 that follows from it (the payload length plus 64 bytes for each value).
///
/// The walk keeps no stack and no state per level: on MessagePack one count of the tokens still to read, on JSON one integer,
/// the depth of the open `[` and `{`. A payload of millions of nested arrays is read in the time of its length.
abstract final class MessageWalk {
  /// The charge of the payload [payload] of a `MESSAGE` or an `OPEN` read on a session of [codec], when [available] bytes of the
  /// per-session budget are left (OT-SES-353): the payload length plus 64 bytes for each value the walk counts.
  ///
  /// The walk stops as soon as the charge passes [available] (OT-SES-354 allows it), so the result is exact only when it fits:
  /// a result above [available] says that it does not, and by how little it is not said.
  static int charge(SessionCodecKind codec, Uint8List payload, int available) {
    final left = available - payload.length;
    if (left < 0) {
      return payload.length;
    }
    // The most values that fit are `left ~/ 64`; one more is enough to know that the charge does not fit.
    final most = left ~/ SessionLimits.frameHoldOverhead + 1;
    final values = count(codec, payload, most);
    return payload.length + values * SessionLimits.frameHoldOverhead;
  }

  /// The number of values the walk counts in [payload], or [most] when it counts more than that and stops.
  static int count(SessionCodecKind codec, Uint8List payload, int most) =>
      codec == SessionCodecKind.messagePack
      ? countMessagePack(payload, most)
      : countJson(payload, most);

  /// The values that a MessagePack payload opens: one for every token, a map key included. The walk stops at the end of the
  /// top-level value, at `c1`, when the payload ends inside a token (the token counts), and once it has counted [most].
  static int countMessagePack(Uint8List payload, int most) {
    var count = 0;
    // The tokens still to read: the one top-level value, and the items and entries of the arrays and maps that were opened.
    var remaining = 1;
    var position = 0;
    final length = payload.length;
    while (remaining > 0 && position < length && count < most) {
      final b = payload[position];
      if (b == 0xc1) {
        break;
      }
      count++;
      remaining--;
      // The header length of the token, the data after it, and the tokens that follow it.
      int header;
      var data = 0;
      var children = 0;
      if (b <= 0x7f || b >= 0xe0) {
        header = 1;
      } else if (b <= 0x8f) {
        header = 1;
        children = 2 * (b & 0x0f);
      } else if (b <= 0x9f) {
        header = 1;
        children = b & 0x0f;
      } else if (b <= 0xbf) {
        header = 1;
        data = b & 0x1f;
      } else {
        switch (b) {
          case 0xc0 || 0xc2 || 0xc3:
            header = 1;
          case 0xc4 || 0xd9:
            (header, data) = _lengthed(payload, position, 1, 2);
          case 0xc5 || 0xda:
            (header, data) = _lengthed(payload, position, 2, 3);
          case 0xc6 || 0xdb:
            (header, data) = _lengthed(payload, position, 4, 5);
          case 0xc7:
            (header, data) = _lengthed(payload, position, 1, 3);
          case 0xc8:
            (header, data) = _lengthed(payload, position, 2, 4);
          case 0xc9:
            (header, data) = _lengthed(payload, position, 4, 6);
          case 0xca:
            header = 1;
            data = 4;
          case 0xcb:
            header = 1;
            data = 8;
          case 0xcc || 0xd0:
            header = 1;
            data = 1;
          case 0xcd || 0xd1:
            header = 1;
            data = 2;
          case 0xce || 0xd2:
            header = 1;
            data = 4;
          case 0xcf || 0xd3:
            header = 1;
            data = 8;
          case 0xd4:
            header = 2;
            data = 1;
          case 0xd5:
            header = 2;
            data = 2;
          case 0xd6:
            header = 2;
            data = 4;
          case 0xd7:
            header = 2;
            data = 8;
          case 0xd8:
            header = 2;
            data = 16;
          case 0xdc:
            (header, children) = _lengthed(payload, position, 2, 3);
          case 0xdd:
            (header, children) = _lengthed(payload, position, 4, 5);
          case 0xde:
            (header, children) = _lengthed(payload, position, 2, 3);
            children *= 2;
          default:
            // 0xdf: a map with a 32-bit count.
            (header, children) = _lengthed(payload, position, 4, 5);
            children *= 2;
        }
      }
      if (header < 0 || position + header + data > length) {
        break;
      }
      position += header + data;
      remaining += children;
    }
    return count;
  }

  /// The header length [header] and the length that follows the first byte at [at], of [width] bytes big-endian; (-1, 0) when
  /// the payload ends inside that length.
  static (int, int) _lengthed(
    Uint8List payload,
    int at,
    int width,
    int header,
  ) {
    if (at + 1 + width > payload.length) {
      return (-1, 0);
    }
    var n = 0;
    for (var i = 0; i < width; i++) {
      // A multiplication and not a shift: a shift truncates to 32 bits where the integers are those of JavaScript.
      n = n * 256 + payload[at + 1 + i];
    }
    return (header, n);
  }

  /// The values that a JSON payload opens: every value and every member name counts one. The walk keeps one depth and stops at
  /// the end of the top-level value, at a byte that starts no token, when the payload ends inside a token, and once it has
  /// counted [most].
  static int countJson(Uint8List payload, int most) {
    var count = 0;
    var depth = 0;
    var i = 0;
    final length = payload.length;
    while (i < length && count < most) {
      final b = payload[i];
      if (b == 0x20 ||
          b == 0x09 ||
          b == 0x0a ||
          b == 0x0d ||
          b == 0x2c ||
          b == 0x3a) {
        // whitespace, `,` and `:` count nothing
        i++;
        continue;
      }
      if (b == 0x5b || b == 0x7b) {
        count++;
        depth++;
        i++;
        continue;
      }
      if (b == 0x5d || b == 0x7d) {
        if (depth == 0) {
          break;
        }
        depth--;
        i++;
        if (depth == 0) {
          break;
        }
        continue;
      }
      if (b == 0x22) {
        count++;
        i++;
        while (i < length && payload[i] != 0x22) {
          // A backslash skips the byte after it.
          i += payload[i] == 0x5c ? 2 : 1;
        }
        i++;
        if (depth == 0) {
          break;
        }
        continue;
      }
      if (b == 0x2d ||
          b == 0x74 ||
          b == 0x66 ||
          b == 0x6e ||
          (b >= 0x30 && b <= 0x39)) {
        count++;
        while (i < length && !_delimiter(payload[i])) {
          i++;
        }
        if (depth == 0) {
          break;
        }
        continue;
      }
      break;
    }
    return count;
  }

  static bool _delimiter(int b) =>
      b == 0x20 ||
      b == 0x09 ||
      b == 0x0a ||
      b == 0x0d ||
      b == 0x2c ||
      b == 0x5d ||
      b == 0x7d ||
      b == 0x3a;
}
