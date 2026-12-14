// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:uuid/uuid_value.dart';

import 'decimal128.dart';
import 'decimal32.dart';
import 'decimal64.dart';
import 'decimal_format.dart';
import 'exact_integers.dart';
import 'float128.dart';
import 'float16.dart';
import 'float32.dart';
import 'int128.dart';
import 'json_value.dart';
import 'local_date.dart';
import 'local_time.dart';
import 'map_key_order.dart';
import 'offset_date_time.dart';
import 'uint128.dart';
import 'uint64.dart';
import 'uri_value.dart';
import 'utf8_text.dart';
import 'uuid_text.dart';
import 'wire_reason.dart';

/// A strict MessagePack writer for every scalar kind and for lists and maps.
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

  // The open lists and maps, and the last key written at each level of a map (null before the first).
  int _depth = 0;
  List<String?>? _previousKeys;

  /// The number of bytes written.
  int get length => _length;

  /// A copy of the bytes written so far.
  Uint8List toBytes() =>
      Uint8List.fromList(Uint8List.sublistView(_buffer, 0, _length));

  /// Forgets the bytes written so far and keeps the buffer.
  void clear() {
    _length = 0;
    _depth = 0;
    _previousKeys = null;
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

  /// Writes a boolean as `c2` or `c3`.
  void writeBoolean(bool value) {
    _reserve(1);
    _buffer[_length++] = value ? 0xc3 : 0xc2;
  }

  /// Writes nil (`c0`), the null of a nullable slot.
  void writeNull() {
    _reserve(1);
    _buffer[_length++] = 0xc0;
  }

  /// Writes [bytes] as the next value: they are already one encoded MessagePack value (OT-SES-611).
  void writeEncodedValue(Uint8List bytes) {
    _reserve(bytes.length);
    _buffer.setRange(_length, _length + bytes.length, bytes);
    _length += bytes.length;
  }

  /// Writes a string as a `str` in its shortest header; a string with an unpaired surrogate is
  /// `unpaired-surrogate` and nothing is written (OT-WIRE-024).
  WireReason writeString(String value) {
    final length = utf8LengthOf(value);
    if (length < 0) {
      return WireReason.unpairedSurrogate;
    }
    _writeStringCore(value, length);
    return WireReason.none;
  }

  /// Writes bytes as a `bin` in its shortest header.
  void writeBytes(Uint8List value) {
    _writeLength(0, 0, 0xc4, 0xc5, 0xc6, value.length);
    _reserve(value.length);
    _buffer.setRange(_length, _length + value.length, value);
    _length += value.length;
  }

  /// Writes a uuid as fixext 16 with code 0x11 and the 16 bytes in RFC 9562 order.
  ///
  /// The bytes come from the text the `UuidValue` of `package:uuid` holds, whatever the case it was
  /// built with; a value whose text is no uuid (braces, no hyphens, a wrong length) is
  /// `non-canonical-text` and nothing is written.
  ///
  /// A value built from uppercase text (`UuidValue.raw('A0000000-...')`) is written as the lowercase uuid
  /// and reads back as the lowercase `UuidValue`, which is not equal to the original (`UuidValue` compares
  /// its text): the wire has one form, and the writer never writes the caller's text (design lock D7). The
  /// result must be checked.
  @useResult
  WireReason writeUuid(UuidValue value) {
    final bits = uuidBitsOf(value);
    if (bits == null) {
      return WireReason.nonCanonicalText;
    }
    _writeFixext16(0x11, bits.$1, bits.$2);
    return WireReason.none;
  }

  /// Writes a uri as a `str` in its shortest header that holds its text, exactly as it is (OT-WIRE-422): the text
  /// of a [UriValue] is in the grammar by construction (ASCII, so its length in bytes is its length), so nothing is
  /// refused here, and nothing is percent-encoded, normalized or taken from [UriValue.uri].
  void writeUri(UriValue value) {
    _writeStringCore(value.text, value.text.length);
  }

  /// Writes a date as the `str` `yyyy-MM-dd`.
  void writeDate(LocalDate value) {
    _writeLength(0xa0, 32, 0xd9, 0xda, 0xdb, dateTextLength);
    _reserve(dateTextLength);
    formatDateInto(value, _buffer, _length);
    _length += dateTextLength;
  }

  /// Writes a time of day as the `str` `HH:mm:ss.ffffff`.
  void writeTime(LocalTime value) {
    _writeLength(0xa0, 32, 0xd9, 0xda, 0xdb, timeTextLength);
    _reserve(timeTextLength);
    formatTimeInto(value, _buffer, _length);
    _length += timeTextLength;
  }

  /// Writes a date and time as the `str` of its strict RFC 3339 text with its offset.
  void writeDateTime(OffsetDateTime value) {
    final length = value.offsetMinutes == 0
        ? dateTimeUtcTextLength
        : dateTimeOffsetTextLength;
    _writeLength(0xa0, 32, 0xd9, 0xda, 0xdb, length);
    _reserve(length);
    formatDateTimeInto(value, _buffer, _length);
    _length += length;
  }

  /// Writes the header of a list (`array`) in its shortest form for [count] items and opens one
  /// level of nesting. Write exactly [count] items, then call [endContainer].
  ///
  /// The 65th level is `depth` and nothing is written (OT-WIRE-600). Throws a [RangeError] for a
  /// [count] below 0 or above 2^32 - 1.
  WireReason writeArrayHeader(int count) =>
      _writeContainerHeader(0x90, 0xdc, 0xdd, count);

  /// Writes the header of a map (`map`) in its shortest form for [count] entries and opens one level
  /// of nesting. Write exactly [count] entries, each a [writeMapKey] and a value, then call
  /// [endContainer]. The refusals are those of [writeArrayHeader].
  WireReason writeMapHeader(int count) {
    final reason = _writeContainerHeader(0x80, 0xde, 0xdf, count);
    if (reason == WireReason.none) {
      _previousKeys?[_depth] = null;
    }
    return reason;
  }

  /// Writes the key of a map entry. Keys go out in ascending order of their UTF-8 bytes
  /// (OT-WIRE-511; sort with [MapKeyOrder.compare]): a key equal to the one before it is
  /// `duplicate-key`, a lower one `unsorted-key`, a key with an unpaired surrogate
  /// `unpaired-surrogate`, and nothing is written for a refusal.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not a value.
  WireReason writeMapKey(String key) {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    final length = utf8LengthOf(key);
    if (length < 0) {
      return WireReason.unpairedSurrogate;
    }
    final keys = _previousKeys ??= List<String?>.filled(maxWireDepth + 1, null);
    final previous = keys[_depth];
    if (previous != null) {
      final order = MapKeyOrder.compare(previous, key);
      if (order == 0) {
        return WireReason.duplicateKey;
      }
      if (order > 0) {
        return WireReason.unsortedKey;
      }
    }
    keys[_depth] = key;
    _writeStringCore(key, length);
    return WireReason.none;
  }

  /// Writes the key of an entry of a map whose keys are uuids (OT-WIRE-513) as a uuid is written:
  /// `fixext 16` with code 0x11. Keys go out in strictly ascending order of their 16 bytes, which is
  /// the order of their canonical texts: a key equal to the one before it (by its bytes, so `ABC...`
  /// and `abc...` are one key) is `duplicate-key`, a lower one `unsorted-key`, a value whose text is no
  /// uuid `non-canonical-text`, and nothing is written for a refusal.
  ///
  /// Sort the keys of a `Map<UuidValue, V>` with [MapKeyOrder.compareUuid], never by `UuidValue.uuid`: the
  /// text a `UuidValue` was built with does not sort like its bytes once a key was built in uppercase. A
  /// key built from uppercase text is written as the lowercase uuid and reads back as the lowercase
  /// `UuidValue`, which is not equal to the original (design lock D7); two keys of the same bits are
  /// `duplicate-key`. The result must be checked.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not a value.
  @useResult
  WireReason writeMapUuidKey(UuidValue key) {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    final bits = uuidBitsOf(key);
    if (bits == null) {
      return WireReason.nonCanonicalText;
    }
    final text = uuidTextOf(bits.$1, bits.$2);
    final keys = _previousKeys ??= List<String?>.filled(maxWireDepth + 1, null);
    final previous = keys[_depth];
    if (previous != null) {
      final order = previous.compareTo(text);
      if (order == 0) {
        return WireReason.duplicateKey;
      }
      if (order > 0) {
        return WireReason.unsortedKey;
      }
    }
    keys[_depth] = text;
    _writeFixext16(0x11, bits.$1, bits.$2);
    return WireReason.none;
  }

  /// Closes the list or map that the last unclosed [writeArrayHeader] or [writeMapHeader] opened.
  ///
  /// Throws a [StateError] when none is open: that is a caller bug, not a value.
  void endContainer() {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    _previousKeys?[_depth] = null;
    _depth--;
  }

  /// Writes the header of a union value (OT-WIRE-530): an `array` of 1 + [memberCount] items and the
  /// case [tag] in the uint family, and opens one level of nesting. Write the [memberCount] members of
  /// the case in position order, then call [endContainer]. An object of a declared type is
  /// [writeArrayHeader] with its member count, then its members in position order (OT-WIRE-520).
  ///
  /// [tag] is the rank of the case id among the union's case ids by UTF-8 bytes. The 65th level is
  /// `depth` and nothing is written. Throws a [RangeError] for a [tag] below 0 or a [memberCount]
  /// outside the array header's range: those are bugs of the generated code, not values.
  WireReason writeUnionStart(int tag, int memberCount) {
    RangeError.checkNotNegative(tag, 'tag');
    final reason = writeArrayHeader(1 + memberCount);
    if (reason == WireReason.none) {
      _writeUnsigned(tag);
    }
    return reason;
  }

  /// Writes one value of the `json` kind (OT-WIRE-540): null, a boolean, an integer, a number, a
  /// string, an array or an object, whole, with the keys of every object in ascending order of their
  /// UTF-8 bytes. A number that is NaN or an infinity is `non-finite`, one that is an integer within
  /// int64 (negative zero included) `integral-double` (OT-WIRE-541), a whole number of magnitude 2^63
  /// or more `range` (OT-WIRE-542), a string or key with an unpaired surrogate `unpaired-surrogate`,
  /// and a tree deeper than the 64 levels that remain (the levels already open count) is `depth`,
  /// judged where the 65th container would open (OT-WIRE-604).
  ///
  /// A refusal writes nothing: the bytes and the open levels are as they were before the call.
  WireReason writeJsonValue(JsonValue value) {
    final length = _length;
    final depth = _depth;
    final reason = _writeTree(value);
    if (reason != WireReason.none) {
      _length = length;
      _depth = depth;
    }
    return reason;
  }

  WireReason _writeTree(JsonValue value) {
    switch (value) {
      case JsonNull():
        writeNull();
      case JsonBoolean(:final value):
        writeBoolean(value);
      case JsonInteger(:final value):
        writeInt64(value);
      case JsonNumber(:final value):
        return jsonNumberRefusal(value) ?? writeBinary64(value);
      case JsonString(:final value):
        return writeString(value);
      case JsonArray(:final items):
        var reason = writeArrayHeader(items.length);
        for (var i = 0; reason == WireReason.none && i < items.length; i++) {
          reason = _writeTree(items[i]);
        }
        if (reason == WireReason.none) {
          endContainer();
        }
        return reason;
      case JsonObject(:final entries):
        var reason = writeMapHeader(entries.length);
        for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
          reason = writeMapKey(entries[i].key);
          if (reason == WireReason.none) {
            reason = _writeTree(entries[i].value);
          }
        }
        if (reason == WireReason.none) {
          endContainer();
        }
        return reason;
    }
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

  WireReason _writeContainerHeader(
    int fixBase,
    int marker16,
    int marker32,
    int count,
  ) {
    RangeError.checkValueInInterval(count, 0, 0xffffffff, 'count');
    if (_depth >= maxWireDepth) {
      return WireReason.depth;
    }
    _depth++;
    _writeLength(fixBase, 16, 0, marker16, marker32, count);
    return WireReason.none;
  }

  void _writeStringCore(String value, int length) {
    _writeLength(0xa0, 32, 0xd9, 0xda, 0xdb, length);
    _reserve(length);
    encodeUtf8Into(value, _buffer, _length);
    _length += length;
  }

  /// Writes the shortest header of a `str`, `bin`, `array` or `map` for [length] (OT-WIRE-011): a fix
  /// form below [fixCount], the 8 bit form when the family has one ([marker8] is 0 when it has not),
  /// then 16 and 32 bits.
  void _writeLength(
    int fixBase,
    int fixCount,
    int marker8,
    int marker16,
    int marker32,
    int length,
  ) {
    if (length < fixCount) {
      _reserve(1);
      _buffer[_length++] = fixBase + length;
    } else if (marker8 != 0 && length <= 0xff) {
      _reserve(2);
      _buffer[_length] = marker8;
      _buffer[_length + 1] = length;
      _length += 2;
    } else if (length <= 0xffff) {
      _reserve(3);
      _buffer[_length] = marker16;
      _data.setUint16(_length + 1, length);
      _length += 3;
    } else {
      _reserve(5);
      _buffer[_length] = marker32;
      _data.setUint32(_length + 1, length);
      _length += 5;
    }
  }
}
