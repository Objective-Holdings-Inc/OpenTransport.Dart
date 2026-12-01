import 'dart:typed_data';

import 'decimal128.dart';
import 'decimal32.dart';
import 'decimal64.dart';
import 'decimal_format.dart';
import 'exact_integers.dart';
import 'float128.dart';
import 'float16.dart';
import 'float32.dart';
import 'int128.dart';
import 'uint128.dart';
import 'uint64.dart';
import 'wire_reason.dart';

/// A strict MessagePack writer for the numeric kinds.
///
/// It writes exactly one form per value (the shortest integer format, the ext codes of OT-WIRE-013,
/// BID decimals) and refuses a value outside the kind instead of rounding or replacing it
/// (OT-WIRE-006). The one replacement is the decimal negative-zero fold (OT-WIRE-305). A method that
/// can refuse returns the [WireReason] and writes nothing on a refusal; a method that cannot returns
/// nothing.
///
/// The bytes collect in a buffer that grows as needed; [toBytes] copies them out and [clear] makes
/// the buffer reusable without allocating a new one.
final class MessagePackWriter {
  /// Starts an empty writer.
  ///
  /// Throws an [UnsupportedError] on a platform without an exact 64-bit `int` (dart2js).
  MessagePackWriter() : _buffer = Uint8List(_initialCapacity) {
    ensureExactIntegers();
    _data = ByteData.sublistView(_buffer);
  }

  static const int _initialCapacity = 256;

  Uint8List _buffer;
  late ByteData _data;
  int _length = 0;

  /// The number of bytes written.
  int get length => _length;

  /// A copy of the bytes written so far.
  Uint8List toBytes() =>
      Uint8List.fromList(Uint8List.sublistView(_buffer, 0, _length));

  /// Forgets the bytes written so far and keeps the buffer.
  void clear() {
    _length = 0;
  }

  /// Writes an int8 in its shortest form; a value outside -128 to 127 is `range`.
  WireReason writeInt8(int value) => _writeSignedChecked(value, -128, 127);

  /// Writes an int16 in its shortest form; a value outside the kind is `range`.
  WireReason writeInt16(int value) => _writeSignedChecked(value, -32768, 32767);

  /// Writes an int32 in its shortest form; a value outside the kind is `range`.
  WireReason writeInt32(int value) =>
      _writeSignedChecked(value, -2147483648, 2147483647);

  /// Writes an int64 in its shortest form, which is also how a duration in microseconds is written.
  void writeInt64(int value) => _writeSigned(value);

  /// Writes a duration as its int64 count of microseconds.
  void writeDuration(Duration value) => _writeSigned(value.inMicroseconds);

  /// Writes a uint8 in its shortest form; a value outside 0 to 255 is `range`.
  WireReason writeUint8(int value) => _writeUnsignedChecked(value, 0xff);

  /// Writes a uint16 in its shortest form; a value outside the kind is `range`.
  WireReason writeUint16(int value) => _writeUnsignedChecked(value, 0xffff);

  /// Writes a uint32 in its shortest form; a value outside the kind is `range`.
  WireReason writeUint32(int value) => _writeUnsignedChecked(value, 0xffffffff);

  /// Writes a uint64 in its shortest form.
  void writeUint64(Uint64 value) => _writeUnsigned(value.bits);

  /// Writes an int128 as fixext 16 with code 0x15, whatever its size.
  void writeInt128(Int128 value) => _writeFixext16(0x15, value.hi, value.lo);

  /// Writes a uint128 as fixext 16 with code 0x16, whatever its size.
  void writeUint128(Uint128 value) => _writeFixext16(0x16, value.hi, value.lo);

  /// Writes a binary16 as fixext 2 with code 0x18; negative zero is carried, NaN and the
  /// infinities are `non-finite`.
  WireReason writeBinary16(Float16 value) {
    if (!value.isFinite) {
      return WireReason.nonFinite;
    }
    _reserve(4);
    _buffer[_length] = 0xd5;
    _buffer[_length + 1] = 0x18;
    _data.setUint16(_length + 2, value.bits);
    _length += 4;
    return WireReason.none;
  }

  /// Writes a binary32 as float 32; negative zero is carried, NaN and the infinities are
  /// `non-finite`.
  WireReason writeBinary32(Float32 value) {
    if (!value.isFinite) {
      return WireReason.nonFinite;
    }
    _reserve(5);
    _buffer[_length] = 0xca;
    _data.setUint32(_length + 1, value.bits);
    _length += 5;
    return WireReason.none;
  }

  /// Writes a binary64 as float 64; negative zero is carried, NaN and the infinities are
  /// `non-finite`.
  WireReason writeBinary64(double value) {
    if (!value.isFinite) {
      return WireReason.nonFinite;
    }
    _reserve(9);
    _buffer[_length] = 0xcb;
    _data.setFloat64(_length + 1, value);
    _length += 9;
    return WireReason.none;
  }

  /// Writes a binary128 as fixext 16 with code 0x17; negative zero is carried, NaN and the
  /// infinities are `non-finite`.
  WireReason writeBinary128(Float128 value) {
    if (!value.isFinite) {
      return WireReason.nonFinite;
    }
    _writeFixext16(0x17, value.hi, value.lo);
    return WireReason.none;
  }

  /// Writes a decimal32 as fixext 4 with code 0x14, keeping its exponent; a negative zero is
  /// written as zero. NaN and the infinities are `non-finite`, bits that are no datum `range`.
  WireReason writeDecimal32(Decimal32 value) {
    var bits = value.bits;
    final reason = validateDecimal32(bits);
    if (reason == WireReason.negativeZero) {
      bits &= ~(1 << 31);
    } else if (reason != WireReason.none) {
      return _toWriteRefusal(reason);
    }
    _reserve(6);
    _buffer[_length] = 0xd6;
    _buffer[_length + 1] = 0x14;
    _data.setUint32(_length + 2, bits);
    _length += 6;
    return WireReason.none;
  }

  /// Writes a decimal64 as fixext 8 with code 0x13, keeping its exponent; a negative zero is
  /// written as zero. NaN and the infinities are `non-finite`, bits that are no datum `range`.
  WireReason writeDecimal64(Decimal64 value) {
    var bits = value.bits;
    final reason = validateDecimal64(bits);
    if (reason == WireReason.negativeZero) {
      bits &= ~(1 << 63);
    } else if (reason != WireReason.none) {
      return _toWriteRefusal(reason);
    }
    _reserve(10);
    _buffer[_length] = 0xd7;
    _buffer[_length + 1] = 0x13;
    _data.setInt64(_length + 2, bits);
    _length += 10;
    return WireReason.none;
  }

  /// Writes a decimal128 as fixext 16 with code 0x12, keeping its exponent; a negative zero is
  /// written as zero. NaN and the infinities are `non-finite`, bits that are no datum `range`.
  WireReason writeDecimal128(Decimal128 value) {
    var hi = value.hi;
    final reason = validateDecimal128(hi, value.lo);
    if (reason == WireReason.negativeZero) {
      hi &= ~(1 << 63);
    } else if (reason != WireReason.none) {
      return _toWriteRefusal(reason);
    }
    _writeFixext16(0x12, hi, value.lo);
    return WireReason.none;
  }

  /// A bit pattern that decodes to no datum is a value outside the kind on the write side.
  static WireReason _toWriteRefusal(WireReason readReason) =>
      readReason == WireReason.nonFinite
      ? WireReason.nonFinite
      : WireReason.range;

  void _reserve(int count) {
    final needed = _length + count;
    if (needed <= _buffer.length) {
      return;
    }
    var capacity = _buffer.length * 2;
    while (capacity < needed) {
      capacity *= 2;
    }
    final grown = Uint8List(capacity)..setRange(0, _length, _buffer);
    _buffer = grown;
    _data = ByteData.sublistView(grown);
  }

  void _writeFixext16(int code, int hi, int lo) {
    _reserve(18);
    _buffer[_length] = 0xd8;
    _buffer[_length + 1] = code;
    _data
      ..setInt64(_length + 2, hi)
      ..setInt64(_length + 10, lo);
    _length += 18;
  }

  WireReason _writeSignedChecked(int value, int min, int max) {
    if (value < min || value > max) {
      return WireReason.range;
    }
    _writeSigned(value);
    return WireReason.none;
  }

  WireReason _writeUnsignedChecked(int value, int max) {
    if (value < 0 || value > max) {
      return WireReason.range;
    }
    _writeUnsigned(value);
    return WireReason.none;
  }

  void _writeSigned(int value) {
    if (value >= 0) {
      _writeUnsigned(value);
    } else if (value >= -32) {
      _reserve(1);
      _buffer[_length++] = value & 0xff;
    } else if (value >= -128) {
      _reserve(2);
      _buffer[_length] = 0xd0;
      _data.setInt8(_length + 1, value);
      _length += 2;
    } else if (value >= -32768) {
      _reserve(3);
      _buffer[_length] = 0xd1;
      _data.setInt16(_length + 1, value);
      _length += 3;
    } else if (value >= -2147483648) {
      _reserve(5);
      _buffer[_length] = 0xd2;
      _data.setInt32(_length + 1, value);
      _length += 5;
    } else {
      _reserve(9);
      _buffer[_length] = 0xd3;
      _data.setInt64(_length + 1, value);
      _length += 9;
    }
  }

  /// Writes [value], read as an unsigned 64-bit pattern, in its shortest uint form.
  void _writeUnsigned(int value) {
    if (value >= 0 && value <= 0x7f) {
      _reserve(1);
      _buffer[_length++] = value;
    } else if (value >= 0 && value <= 0xff) {
      _reserve(2);
      _buffer[_length] = 0xcc;
      _buffer[_length + 1] = value;
      _length += 2;
    } else if (value >= 0 && value <= 0xffff) {
      _reserve(3);
      _buffer[_length] = 0xcd;
      _data.setUint16(_length + 1, value);
      _length += 3;
    } else if (value >= 0 && value <= 0xffffffff) {
      _reserve(5);
      _buffer[_length] = 0xce;
      _data.setUint32(_length + 1, value);
      _length += 5;
    } else {
      _reserve(9);
      _buffer[_length] = 0xcf;
      _data.setInt64(_length + 1, value);
      _length += 9;
    }
  }
}
