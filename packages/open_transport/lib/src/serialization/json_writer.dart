// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:uuid/uuid_value.dart';

import 'base64_text.dart';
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

/// The size of the string token `"$type"` in bytes, quotes included.
const int _typeKeyLength = 7;

/// A strict JSON writer for every kind: the canonical text of each value (`spec/number-text.md`,
/// OT-WIRE-022) with no whitespace anywhere.
///
/// Each `write` method appends the one text of a value and refuses a value outside the kind instead
/// of rounding or replacing it: it returns the [WireReason] and appends nothing. The one replacement
/// is the decimal negative-zero fold (OT-WIRE-305). The writer places the commas and colons of lists
/// and maps itself; the caller writes the values in order. The text collects in a buffer; [toBytes]
/// copies it out and [clear] makes the buffer reusable.
final class JsonWriter {
  /// Starts an empty writer.
  ///
  /// Throws an [UnsupportedError] on a platform without an exact 64-bit `int` (dart2js).
  JsonWriter() {
    ensureExactIntegers();
  }

  Uint8List _buffer = Uint8List(128);
  int _length = 0;

  // The open lists and maps: whether each level holds an item yet, whether a key has just been
  // written (its value takes no comma), and the last key written at each level of a map.
  int _depth = 0;
  final Uint8List _hasItems = Uint8List(maxWireDepth + 1);
  bool _afterKey = false;
  List<String?>? _previousKeys;

  /// The number of bytes written.
  int get length => _length;

  /// A copy of the text written so far, as ASCII bytes.
  Uint8List toBytes() =>
      Uint8List.fromList(Uint8List.sublistView(_buffer, 0, _length));

  /// The text written so far.
  String toText() => decodeUtf8(_buffer, 0, _length);

  /// Forgets the text written so far and keeps the buffer.
  void clear() {
    _length = 0;
    _depth = 0;
    _afterKey = false;
    _previousKeys = null;
    _hasItems.fillRange(0, _hasItems.length, 0);
  }

  /// Writes an int8; a value outside -128 to 127 is `range`.
  WireReason writeInt8(int value) => _writeChecked(value, -128, 127);

  /// Writes an int16; a value outside the kind is `range`.
  WireReason writeInt16(int value) => _writeChecked(value, -32768, 32767);

  /// Writes an int32; a value outside the kind is `range`.
  WireReason writeInt32(int value) =>
      _writeChecked(value, -2147483648, 2147483647);

  /// Writes an int64, which is also the text of a duration in microseconds.
  void writeInt64(int value) => _writeValue(value.toString());

  /// Writes a duration as its int64 count of microseconds.
  void writeDuration(Duration value) =>
      _writeValue(value.inMicroseconds.toString());

  /// Writes a uint8; a value outside 0 to 255 is `range`.
  WireReason writeUint8(int value) => _writeChecked(value, 0, 0xff);

  /// Writes a uint16; a value outside the kind is `range`.
  WireReason writeUint16(int value) => _writeChecked(value, 0, 0xffff);

  /// Writes a uint32; a value outside the kind is `range`.
  WireReason writeUint32(int value) => _writeChecked(value, 0, 0xffffffff);

  /// Writes a uint64.
  void writeUint64(Uint64 value) => _writeValue(value.toString());

  /// Writes an int128.
  void writeInt128(Int128 value) => _writeValue(value.toString());

  /// Writes a uint128.
  void writeUint128(Uint128 value) => _writeValue(value.toString());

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
    _writeValue(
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
    _writeValue(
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
    _writeValue(decimalText(hi < 0 && !zero, digits, exponent));
    return WireReason.none;
  }

  /// Writes `true` or `false`.
  void writeBoolean(bool value) => _writeValue(value ? 'true' : 'false');

  /// Writes `null`, the null of a nullable slot.
  void writeNull() => _writeValue('null');

  /// Writes [bytes] as the next value: they are already one encoded JSON value (OT-SES-611).
  void writeEncodedValue(Uint8List bytes) {
    _beginValue();
    _reserve(bytes.length);
    _buffer.setRange(_length, _length + bytes.length, bytes);
    _length += bytes.length;
  }

  /// Writes a string with the canonical escapes of OT-WIRE-022; a string with an unpaired
  /// surrogate is `unpaired-surrogate` and nothing is written (OT-WIRE-024).
  WireReason writeString(String value) {
    final length = _jsonStringLength(value);
    if (length < 0) {
      return WireReason.unpairedSurrogate;
    }
    _beginValue();
    _appendString(value, length);
    return WireReason.none;
  }

  /// Writes bytes as a string of padded standard base64 (OT-WIRE-403).
  void writeBytes(Uint8List value) {
    _beginValue();
    final length = base64TextLength(value.length);
    _reserve(length + 2);
    _buffer[_length++] = 0x22;
    _length = base64EncodeInto(value, _buffer, _length);
    _buffer[_length++] = 0x22;
  }

  /// Writes a uuid as its lowercase RFC 9562 text in a string.
  ///
  /// The text is made from the 128 bits of the text the `UuidValue` of `package:uuid` holds, whatever
  /// the case it was built with; a value whose text is no uuid (braces, no hyphens, a wrong length)
  /// is `non-canonical-text` and nothing is written.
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
    _beginValue();
    _reserve(uuidTextLength + 2);
    _buffer[_length++] = 0x22;
    formatUuidInto(bits.$1, bits.$2, _buffer, _length);
    _length += uuidTextLength;
    _buffer[_length++] = 0x22;
    return WireReason.none;
  }

  /// Writes a uri as a JSON string that holds its text, exactly as it is (OT-WIRE-422): the text of a [UriValue] is in
  /// the grammar by construction, which holds no character that a JSON string escapes, so nothing is refused here,
  /// and nothing is percent-encoded, normalized or taken from [UriValue.uri].
  void writeUri(UriValue value) {
    _beginValue();
    _appendString(value.text, value.text.length + 2);
  }

  /// Writes a date as the string `yyyy-MM-dd`.
  void writeDate(LocalDate value) {
    _beginValue();
    _reserve(dateTextLength + 2);
    _buffer[_length++] = 0x22;
    formatDateInto(value, _buffer, _length);
    _length += dateTextLength;
    _buffer[_length++] = 0x22;
  }

  /// Writes a time of day as the string `HH:mm:ss.ffffff`.
  void writeTime(LocalTime value) {
    _beginValue();
    _reserve(timeTextLength + 2);
    _buffer[_length++] = 0x22;
    formatTimeInto(value, _buffer, _length);
    _length += timeTextLength;
    _buffer[_length++] = 0x22;
  }

  /// Writes a date and time as the string of its strict RFC 3339 text with its offset.
  void writeDateTime(OffsetDateTime value) {
    _beginValue();
    _reserve(dateTimeOffsetTextLength + 2);
    _buffer[_length++] = 0x22;
    _length += formatDateTimeInto(value, _buffer, _length);
    _buffer[_length++] = 0x22;
  }

  /// Writes the `[` of a list and opens one level of nesting; close it with [writeArrayEnd]. The
  /// 65th level is `depth` and nothing is written (OT-WIRE-600).
  WireReason writeArrayStart() => _writeContainerStart(0x5b);

  /// Writes the `]` that closes the list opened last. Throws a [StateError] when none is open: that
  /// is a caller bug, not a value.
  void writeArrayEnd() => _writeContainerEnd(0x5d);

  /// Writes the `{` of a map or of an object of a declared type and opens one level of nesting; close
  /// it with [writeObjectEnd]. The 65th level is `depth` and nothing is written (OT-WIRE-600). A map
  /// follows with [writeMapKey]; an object type with [writeMemberName].
  WireReason writeObjectStart() => _writeContainerStart(0x7b);

  /// Writes the `}` that closes the map or object opened last. Throws a [StateError] when none is
  /// open: that is a caller bug, not a value.
  void writeObjectEnd() => _writeContainerEnd(0x7d);

  /// Writes the key of a map entry and its `:`; the value follows. Keys go out in ascending order
  /// of their UTF-8 bytes (OT-WIRE-511; sort with [MapKeyOrder.compare]): a key equal to the one
  /// before it is `duplicate-key`, a lower one `unsorted-key`, a key with an unpaired surrogate
  /// `unpaired-surrogate`, and nothing is written for a refusal.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not a value.
  WireReason writeMapKey(String key) {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    final length = _jsonStringLength(key);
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
    _writeKey(key, length);
    return WireReason.none;
  }

  /// Writes the key of an entry of a map whose keys are uuids (OT-WIRE-513) as the canonical
  /// lowercase text of a uuid, and its `:`; the value follows. Keys go out in strictly ascending order
  /// of their 16 bytes, which is the order of their canonical texts: a key equal to the one before it
  /// (by its bytes, so `ABC...` and `abc...` are one key) is `duplicate-key`, a lower one
  /// `unsorted-key`, a value whose text is no uuid `non-canonical-text`, and nothing is written for a
  /// refusal.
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
    _writeKey(text, uuidTextLength + 2);
    return WireReason.none;
  }

  /// Writes the name of a member of an object of a declared type and its `:`; the value follows
  /// (OT-WIRE-525). Open the object with [writeObjectStart] and write every member, in position order
  /// (OT-WIRE-523), whatever its value: a null member is [writeNull], never omitted (OT-WIRE-551).
  /// Close it with [writeObjectEnd].
  ///
  /// [name] is a wire name of the generated code, `^[a-z][A-Za-z0-9]*$` (OT-WIRE-527), so it needs no
  /// escape and no order check: the order is the type's, not the bytes'. A name with an unpaired
  /// surrogate is `unpaired-surrogate` and nothing is written.
  ///
  /// Throws a [StateError] when no object is open: that is a caller bug, not a value.
  WireReason writeMemberName(String name) {
    if (_depth == 0) {
      throw StateError('No object is open.');
    }
    final length = _jsonStringLength(name);
    if (length < 0) {
      return WireReason.unpairedSurrogate;
    }
    _writeKey(name, length);
    return WireReason.none;
  }

  /// Writes the `{` and the `"$type":"<caseId>"` of a union value and opens one level of nesting
  /// (OT-WIRE-530); the 65th level is `depth` and nothing is written. Write the members of the case
  /// that follows as those of an object, with [writeMemberName], and close it with [writeObjectEnd].
  WireReason writeUnionStart(String caseId) {
    final length = _jsonStringLength(caseId);
    if (length < 0) {
      return WireReason.unpairedSurrogate;
    }
    final reason = writeObjectStart();
    if (reason != WireReason.none) {
      return reason;
    }
    _writeKey(r'$type', _typeKeyLength);
    _beginValue();
    _appendString(caseId, length);
    return WireReason.none;
  }

  /// Writes one value of the `json` kind (OT-WIRE-540): null, a boolean, an integer, a number, a
  /// string, an array or an object, whole, with the keys of every object in ascending order of their
  /// UTF-8 bytes. A number that is NaN or an infinity is `non-finite`, one that is an integer within
  /// int64 (negative zero included) `integral-double` (OT-WIRE-541), a whole number of magnitude 2^63
  /// or more `range` (OT-WIRE-542), a string or key with an unpaired
  /// surrogate `unpaired-surrogate`, and a tree deeper than the 64 levels that remain (the levels
  /// already open count) is `depth`, judged where the 65th container would open (OT-WIRE-604).
  ///
  /// A refusal writes nothing: the text is as it was before the call.
  WireReason writeJsonValue(JsonValue value) {
    final length = _length;
    final depth = _depth;
    final afterKey = _afterKey;
    final hadItems = _hasItems[depth];
    final reason = _writeTree(value);
    if (reason != WireReason.none) {
      _length = length;
      _depth = depth;
      _afterKey = afterKey;
      _hasItems[depth] = hadItems;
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
        var reason = writeArrayStart();
        for (var i = 0; reason == WireReason.none && i < items.length; i++) {
          reason = _writeTree(items[i]);
        }
        if (reason == WireReason.none) {
          writeArrayEnd();
        }
        return reason;
      case JsonObject(:final entries):
        var reason = writeObjectStart();
        for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
          reason = writeMapKey(entries[i].key);
          if (reason == WireReason.none) {
            reason = _writeTree(entries[i].value);
          }
        }
        if (reason == WireReason.none) {
          writeObjectEnd();
        }
        return reason;
    }
    return WireReason.none;
  }

  void _writeKey(String key, int length) {
    _beginValue();
    _appendString(key, length);
    _appendByte(0x3a);
    _afterKey = true;
  }

  WireReason _writeContainerStart(int open) {
    if (_depth >= maxWireDepth) {
      return WireReason.depth;
    }
    _beginValue();
    _appendByte(open);
    _depth++;
    _hasItems[_depth] = 0;
    _previousKeys?[_depth] = null;
    return WireReason.none;
  }

  void _writeContainerEnd(int close) {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    _appendByte(close);
    _depth--;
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
    _writeValue(value.toString());
    return WireReason.none;
  }

  WireReason _writeFloat(bool isFinite, BinaryFormat format, BigInt bits) {
    if (!isFinite) {
      return WireReason.nonFinite;
    }
    _writeValue(format.format(bits));
    return WireReason.none;
  }

  /// Appends the text of one value: the comma before it when it is not the first item of its list
  /// or map, then the text.
  void _writeValue(String text) {
    _beginValue();
    _append(text);
  }

  void _beginValue() {
    if (_afterKey) {
      _afterKey = false;
    } else if (_depth > 0) {
      if (_hasItems[_depth] != 0) {
        _appendByte(0x2c);
      } else {
        _hasItems[_depth] = 1;
      }
    }
  }

  void _reserve(int count) {
    final needed = _length + count;
    if (needed > _buffer.length) {
      var capacity = _buffer.length * 2;
      while (capacity < needed) {
        capacity *= 2;
      }
      _buffer = Uint8List(capacity)..setRange(0, _length, _buffer);
    }
  }

  void _appendByte(int byte) {
    _reserve(1);
    _buffer[_length++] = byte;
  }

  void _append(String text) {
    _reserve(text.length);
    for (var i = 0; i < text.length; i++) {
      _buffer[_length++] = text.codeUnitAt(i);
    }
  }

  /// Appends a string token: the quotes, and the canonical escapes of OT-WIRE-022 in between.
  /// [length] is the size of the whole token in bytes ([_jsonStringLength]).
  void _appendString(String value, int length) {
    _reserve(length);
    _buffer[_length++] = 0x22;
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit < 0x20 || unit == 0x22 || unit == 0x5c) {
        _buffer[_length++] = 0x5c;
        switch (unit) {
          case 0x22:
            _buffer[_length++] = 0x22;
          case 0x5c:
            _buffer[_length++] = 0x5c;
          case 0x08:
            _buffer[_length++] = 0x62;
          case 0x09:
            _buffer[_length++] = 0x74;
          case 0x0a:
            _buffer[_length++] = 0x6e;
          case 0x0c:
            _buffer[_length++] = 0x66;
          case 0x0d:
            _buffer[_length++] = 0x72;
          default:
            final low = unit & 0xf;
            _buffer[_length++] = 0x75;
            _buffer[_length++] = 0x30;
            _buffer[_length++] = 0x30;
            _buffer[_length++] = 0x30 + (unit >> 4);
            _buffer[_length++] = low < 10 ? 0x30 + low : 0x61 + low - 10;
        }
      } else if (unit < 0x80) {
        _buffer[_length++] = unit;
      } else if (unit < 0x800) {
        _buffer[_length++] = 0xc0 | (unit >> 6);
        _buffer[_length++] = 0x80 | (unit & 0x3f);
      } else if (unit >= 0xd800 && unit <= 0xdbff) {
        final scalar =
            0x10000 + ((unit & 0x3ff) << 10) + (value.codeUnitAt(++i) & 0x3ff);
        _buffer[_length++] = 0xf0 | (scalar >> 18);
        _buffer[_length++] = 0x80 | ((scalar >> 12) & 0x3f);
        _buffer[_length++] = 0x80 | ((scalar >> 6) & 0x3f);
        _buffer[_length++] = 0x80 | (scalar & 0x3f);
      } else {
        _buffer[_length++] = 0xe0 | (unit >> 12);
        _buffer[_length++] = 0x80 | ((unit >> 6) & 0x3f);
        _buffer[_length++] = 0x80 | (unit & 0x3f);
      }
    }
    _buffer[_length++] = 0x22;
  }

  /// The size in bytes of the string token of [value] (quotes and escapes included), or -1 when it
  /// holds an unpaired surrogate.
  static int _jsonStringLength(String value) {
    final utf8 = utf8LengthOf(value);
    if (utf8 < 0) {
      return -1;
    }
    var extra = 2;
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit == 0x22 || unit == 0x5c || unit == 0x08 || unit == 0x09) {
        extra++;
      } else if (unit == 0x0a || unit == 0x0c || unit == 0x0d) {
        extra++;
      } else if (unit < 0x20) {
        extra += 5;
      }
    }
    return utf8 + extra;
  }
}
