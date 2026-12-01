import 'dart:typed_data';

import 'bits.dart';
import 'exact_integers.dart';
import 'utf8_text.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// The length of the canonical text of a uuid, in characters.
const int uuidTextLength = 36;

const String _hexDigits = '0123456789abcdef';

/// A 128-bit identifier: the `uuid` slot kind.
///
/// A value over the 16 bytes in RFC 9562 order, the order of the hex digits of the canonical text.
/// On MessagePack it is `fixext 16` with code `0x11` and those 16 bytes, never the text. On JSON,
/// and in URL paths, it is the RFC 9562 text in lowercase: 8, 4, 4, 4 and 12 hex digits joined by
/// `-`; every other spelling is refused (OT-WIRE-404, OT-WIRE-405).
///
/// This type has no dependency on a uuid package. Application code that holds identifiers as
/// `UuidValue` from `package:uuid` converts with `UuidValue.fromByteList(id.toBytes())` and
/// `WireUuid.fromBytes(value.toBytes())`; the optional package `open_transport_uuid_value` ships
/// those two conversions as extension methods.
final class WireUuid implements Comparable<WireUuid> {
  /// The value with these 64-bit patterns of the 128 bits, [hi] first (the first 8 bytes).
  const WireUuid.fromParts(this.hi, this.lo);

  /// The value of the 16 [bytes] in RFC 9562 order; throws a [RangeError] for another length.
  factory WireUuid.fromBytes(Uint8List bytes) {
    ensureExactIntegers();
    RangeError.checkValueInInterval(bytes.length, 16, 16, 'bytes.length');
    final data = ByteData.sublistView(bytes);
    return WireUuid.fromParts(data.getInt64(0), data.getInt64(8));
  }

  /// Reads the canonical lowercase text and refuses every other spelling with a [WireException]
  /// (`non-canonical-text`).
  factory WireUuid.parse(String text) {
    final bytes = canonicalTextBytes(text);
    final value = parseUuidText(bytes, 0, bytes.length);
    if (value == null) {
      throw WireException(
        WireReason.nonCanonicalText,
        'not a canonical uuid text: $text',
      );
    }
    return value;
  }

  /// The nil uuid, 128 zero bits.
  static const WireUuid nil = WireUuid.fromParts(0, 0);

  /// The first 8 bytes as an `int` pattern.
  final int hi;

  /// The last 8 bytes as an `int` pattern.
  final int lo;

  /// The 16 bytes in RFC 9562 order.
  Uint8List toBytes() {
    ensureExactIntegers();
    final bytes = Uint8List(16);
    ByteData.sublistView(bytes)
      ..setInt64(0, hi)
      ..setInt64(8, lo);
    return bytes;
  }

  /// Orders by the unsigned value of the 16 bytes.
  @override
  int compareTo(WireUuid other) {
    if (hi != other.hi) {
      return unsignedLess(hi, other.hi) ? -1 : 1;
    }
    if (lo != other.lo) {
      return unsignedLess(lo, other.lo) ? -1 : 1;
    }
    return 0;
  }

  @override
  bool operator ==(Object other) =>
      other is WireUuid && other.hi == hi && other.lo == lo;

  @override
  int get hashCode => Object.hash(hi, lo);

  /// The canonical lowercase text.
  @override
  String toString() {
    final text = Uint8List(uuidTextLength);
    formatUuidInto(this, text, 0);
    return String.fromCharCodes(text);
  }
}

/// Writes the canonical text of [value] into [target] at [offset] ([uuidTextLength] bytes).
void formatUuidInto(WireUuid value, Uint8List target, int offset) {
  var at = offset;
  for (var i = 0; i < 32; i++) {
    if (i == 8 || i == 12 || i == 16 || i == 20) {
      target[at++] = 0x2d;
    }
    final word = i < 16 ? value.hi : value.lo;
    final shift = 60 - (i % 16) * 4;
    target[at++] = _hexDigits.codeUnitAt((word >>> shift) & 0xf);
  }
}

int _hexValue(int digit) {
  if (digit >= 0x30 && digit <= 0x39) {
    return digit - 0x30;
  }
  return digit >= 0x61 && digit <= 0x66 ? digit - 0x61 + 10 : -1;
}

/// The value of the canonical text from [start] to [end], or null for any other spelling: uppercase,
/// braces, no hyphens, a `urn:uuid:` prefix, hyphens in the wrong place.
WireUuid? parseUuidText(Uint8List text, int start, int end) {
  if (end - start != uuidTextLength) {
    return null;
  }
  var hi = 0;
  var lo = 0;
  var digits = 0;
  for (var i = 0; i < uuidTextLength; i++) {
    final character = text[start + i];
    if (i == 8 || i == 13 || i == 18 || i == 23) {
      if (character != 0x2d) {
        return null;
      }
      continue;
    }
    final value = _hexValue(character);
    if (value < 0) {
      return null;
    }
    if (digits < 16) {
      hi = (hi << 4) | value;
    } else {
      lo = (lo << 4) | value;
    }
    digits++;
  }
  return WireUuid.fromParts(hi, lo);
}
