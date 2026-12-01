import 'dart:typed_data';

import 'binary_format.dart';
import 'bits.dart';
import 'decimal128.dart';
import 'decimal32.dart';
import 'decimal64.dart';
import 'decimal_format.dart';
import 'decimal_text.dart';
import 'double_bits.dart';
import 'exact_integers.dart';
import 'float128.dart';
import 'float16.dart';
import 'float32.dart';
import 'int128.dart';
import 'uint128.dart';
import 'uint64.dart';
import 'wire_reason.dart';

/// A writer of the canonical JSON text of every numeric kind (`spec/number-text.md`).
///
/// Each `write` method appends the one text of a value, with no separator and no whitespace, and
/// refuses a value outside the kind instead of rounding or replacing it: it returns the
/// [WireReason] and appends nothing. The one replacement is the decimal negative-zero fold
/// (OT-WIRE-305). The text collects in a buffer; [toBytes] copies it out and [clear] makes the
/// buffer reusable.
final class JsonNumberWriter {
  /// Starts an empty writer.
  ///
  /// Throws an [UnsupportedError] on a platform without an exact 64-bit `int` (dart2js).
  JsonNumberWriter() {
    ensureExactIntegers();
  }

  Uint8List _buffer = Uint8List(128);
  int _length = 0;

  /// The number of bytes written.
  int get length => _length;

  /// A copy of the text written so far, as ASCII bytes.
  Uint8List toBytes() =>
      Uint8List.fromList(Uint8List.sublistView(_buffer, 0, _length));

  /// The text written so far.
  String toText() => String.fromCharCodes(_buffer, 0, _length);

  /// Forgets the text written so far and keeps the buffer.
  void clear() {
    _length = 0;
  }

  /// Writes an int8; a value outside -128 to 127 is `range`.
  WireReason writeInt8(int value) => _writeChecked(value, -128, 127);

  /// Writes an int16; a value outside the kind is `range`.
  WireReason writeInt16(int value) => _writeChecked(value, -32768, 32767);

  /// Writes an int32; a value outside the kind is `range`.
  WireReason writeInt32(int value) =>
      _writeChecked(value, -2147483648, 2147483647);

  /// Writes an int64, which is also the text of a duration in microseconds.
  void writeInt64(int value) => _writeAscii(value.toString());

  /// Writes a duration as its int64 count of microseconds.
  void writeDuration(Duration value) =>
      _writeAscii(value.inMicroseconds.toString());

  /// Writes a uint8; a value outside 0 to 255 is `range`.
  WireReason writeUint8(int value) => _writeChecked(value, 0, 0xff);

  /// Writes a uint16; a value outside the kind is `range`.
  WireReason writeUint16(int value) => _writeChecked(value, 0, 0xffff);

  /// Writes a uint32; a value outside the kind is `range`.
  WireReason writeUint32(int value) => _writeChecked(value, 0, 0xffffffff);

  /// Writes a uint64.
  void writeUint64(Uint64 value) => _writeAscii(value.toString());

  /// Writes an int128.
  void writeInt128(Int128 value) => _writeAscii(value.toString());

  /// Writes a uint128.
  void writeUint128(Uint128 value) => _writeAscii(value.toString());

  /// Writes a binary16; negative zero is `-0`, NaN and the infinities are `non-finite`.
  WireReason writeBinary16(Float16 value) => _writeFloat(
    value.isFinite,
    BinaryFormat.binary16,
    BigInt.from(value.bits),
  );

  /// Writes a binary32; negative zero is `-0`, NaN and the infinities are `non-finite`.
  WireReason writeBinary32(Float32 value) => _writeFloat(
    value.isFinite,
    BinaryFormat.binary32,
    BigInt.from(value.bits),
  );

  /// Writes a binary64; negative zero is `-0`, NaN and the infinities are `non-finite`.
  WireReason writeBinary64(double value) => _writeFloat(
    value.isFinite,
    BinaryFormat.binary64,
    doubleToBigIntBits(value),
  );

  /// Writes a binary128; negative zero is `-0`, NaN and the infinities are `non-finite`.
  WireReason writeBinary128(Float128 value) =>
      _writeFloat(value.isFinite, BinaryFormat.binary128, value.bits);

  /// Writes a decimal32 in its to-scientific-string text, keeping its exponent; a negative zero is
  /// written as zero. NaN and the infinities are `non-finite`, bits that are no datum `range`.
  WireReason writeDecimal32(Decimal32 value) {
    final bits = value.bits;
    final reason = validateDecimal32(bits);
    if (reason != WireReason.none && reason != WireReason.negativeZero) {
      return _toWriteRefusal(reason);
    }
    final large = ((bits >> 26) & 0x1f) >= 24;
    final coefficient = large ? (1 << 23) | (bits & 0x1fffff) : bits & 0x7fffff;
    final exponent = (large ? (bits >> 21) & 0xff : (bits >> 23) & 0xff) - 101;
    _writeAscii(
      decimalText(
        (bits >> 31) != 0 && coefficient != 0,
        coefficient.toString(),
        exponent,
      ),
    );
    return WireReason.none;
  }

  /// Writes a decimal64 in its to-scientific-string text, keeping its exponent; a negative zero is
  /// written as zero. NaN and the infinities are `non-finite`, bits that are no datum `range`.
  WireReason writeDecimal64(Decimal64 value) {
    final bits = value.bits;
    final reason = validateDecimal64(bits);
    if (reason != WireReason.none && reason != WireReason.negativeZero) {
      return _toWriteRefusal(reason);
    }
    final large = ((bits >>> 58) & 0x1f) >= 24;
    final coefficient = large
        ? (1 << 53) | (bits & 0x7ffffffffffff)
        : bits & 0x1fffffffffffff;
    final exponent =
        (large ? (bits >>> 51) & 0x3ff : (bits >>> 53) & 0x3ff) - 398;
    _writeAscii(
      decimalText(
        bits < 0 && coefficient != 0,
        coefficient.toString(),
        exponent,
      ),
    );
    return WireReason.none;
  }

  /// Writes a decimal128 in its to-scientific-string text, keeping its exponent; a negative zero is
  /// written as zero. NaN and the infinities are `non-finite`, bits that are no datum `range`.
  WireReason writeDecimal128(Decimal128 value) {
    final hi = value.hi;
    final lo = value.lo;
    final reason = validateDecimal128(hi, lo);
    if (reason != WireReason.none && reason != WireReason.negativeZero) {
      return _toWriteRefusal(reason);
    }
    final exponent = ((hi >>> 49) & 0x3fff) - 6176;
    final coefficientHi = hi & 0x1ffffffffffff;
    final digits = coefficientHi == 0 && lo >= 0
        ? lo.toString()
        : ((BigInt.from(coefficientHi) << 64) | unsignedToBigInt(lo))
              .toString();
    final zero = coefficientHi == 0 && lo == 0;
    _writeAscii(decimalText(hi < 0 && !zero, digits, exponent));
    return WireReason.none;
  }

  /// A bit pattern that decodes to no datum is a value outside the kind on the write side.
  static WireReason _toWriteRefusal(WireReason readReason) =>
      readReason == WireReason.nonFinite
      ? WireReason.nonFinite
      : WireReason.range;

  WireReason _writeChecked(int value, int min, int max) {
    if (value < min || value > max) {
      return WireReason.range;
    }
    _writeAscii(value.toString());
    return WireReason.none;
  }

  WireReason _writeFloat(bool isFinite, BinaryFormat format, BigInt bits) {
    if (!isFinite) {
      return WireReason.nonFinite;
    }
    _writeAscii(format.format(bits));
    return WireReason.none;
  }

  void _writeAscii(String text) {
    final needed = _length + text.length;
    if (needed > _buffer.length) {
      var capacity = _buffer.length * 2;
      while (capacity < needed) {
        capacity *= 2;
      }
      _buffer = Uint8List(capacity)..setRange(0, _length, _buffer);
    }
    for (var i = 0; i < text.length; i++) {
      _buffer[_length++] = text.codeUnitAt(i);
    }
  }
}
