// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:uuid/uuid_value.dart';

import 'bits.dart';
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

const int _nil = 0xc0;
const int _neverUsed = 0xc1;
const int _false = 0xc2;
const int _true = 0xc3;
const int _bin8 = 0xc4;
const int _bin16 = 0xc5;
const int _bin32 = 0xc6;
const int _float32 = 0xca;
const int _float64 = 0xcb;
const int _fixext2 = 0xd5;
const int _fixext4 = 0xd6;
const int _fixext8 = 0xd7;
const int _fixext16 = 0xd8;

const int _str8 = 0xd9;
const int _str16 = 0xda;
const int _str32 = 0xdb;

const int _extUuid = 0x11;
const int _extInt128 = 0x15;
const int _extUint128 = 0x16;
const int _extBinary128 = 0x17;
const int _extBinary16 = 0x18;
const int _extDecimal128 = 0x12;
const int _extDecimal64 = 0x13;
const int _extDecimal32 = 0x14;

/// A strict MessagePack reader over one body, for every scalar kind and for lists and maps.
///
/// Every read either returns the value, or returns null and sets [reason] to the one reason the
/// bytes are refused; nothing is converted, defaulted or skipped. After a refusal the reader is
/// finished: the read of the whole body has failed, every later read returns null, and [reason]
/// keeps the first refusal. A read never throws for malformed input.
///
/// The header decides before the payload: a fixext names its code and width in two bytes, and the
/// reader judges the code first (`ext-mismatch`), then the width (`length`), then whether the
/// payload is complete (`under-read`). A shortest-form violation is judged before range, so
/// `d3 ff..ff` in a uint64 slot is `non-shortest`, not `range`.
final class MessagePackReader {
  /// Starts reading at the first byte of [input], the MessagePack bytes of one body.
  ///
  /// Throws an [UnsupportedError] on a platform without an exact 64-bit `int` (dart2js).
  MessagePackReader(Uint8List input)
    : _input = input,
      _data = ByteData.sublistView(input) {
    ensureExactIntegers();
  }

  final Uint8List _input;
  final ByteData _data;
  int _position = 0;
  WireReason _reason = WireReason.none;

  // The last integer token: its sign and its magnitude as an unsigned 64-bit pattern.
  bool _negative = false;
  int _magnitude = 0;

  // The open lists and maps, and the last key read at each level of a map (null before the first).
  int _depth = 0;
  List<String?>? _previousKeys;

  // The payload of the last str token read: its first and last byte.
  int _payloadStart = 0;
  int _payloadEnd = 0;

  /// The reason of the first refusal, or [WireReason.none] while every read has succeeded.
  WireReason get reason => _reason;

  /// The number of bytes consumed.
  int get position => _position;

  /// The number of bytes not yet consumed.
  int get remaining => _input.length - _position;

  /// Checks that the body ended with its value (OT-WIRE-004).
  ///
  /// Returns [WireReason.none], the reason of an earlier refusal, or [WireReason.trailingBytes].
  WireReason finish() {
    if (_reason == WireReason.none && _position != _input.length) {
      _reason = WireReason.trailingBytes;
    }
    return _reason;
  }

  /// Reads an int8.
  int? readInt8() => _readSignedNarrow(127, 128);

  /// Reads an int16.
  int? readInt16() => _readSignedNarrow(32767, 32768);

  /// Reads an int32.
  int? readInt32() => _readSignedNarrow(2147483647, 2147483648);

  /// Reads an int64, which is also how a duration in microseconds is read.
  int? readInt64() {
    if (!_readIntegerToken()) {
      return null;
    }
    if (_negative) {
      // A magnitude of 2^63 is the pattern `minInt`, whose negation is itself.
      if (_magnitude < 0 && _magnitude != minInt64) {
        return _fail(WireReason.range);
      }
      return 0 - _magnitude;
    }
    return _magnitude < 0 ? _fail(WireReason.range) : _magnitude;
  }

  /// Reads a duration: an int64 count of microseconds.
  Duration? readDuration() {
    final microseconds = readInt64();
    return microseconds == null ? null : Duration(microseconds: microseconds);
  }

  /// Reads a uint8.
  int? readUint8() => _readUnsignedNarrow(0xff);

  /// Reads a uint16.
  int? readUint16() => _readUnsignedNarrow(0xffff);

  /// Reads a uint32.
  int? readUint32() => _readUnsignedNarrow(0xffffffff);

  /// Reads a uint64.
  Uint64? readUint64() {
    if (!_readIntegerToken()) {
      return null;
    }
    return _negative ? _fail(WireReason.range) : Uint64.fromBits(_magnitude);
  }

  /// Reads an int128 (fixext 16, code 0x15).
  Int128? readInt128() {
    final offset = _readFixext(_fixext16, _extInt128);
    return offset < 0
        ? null
        : Int128.fromParts(_data.getInt64(offset), _data.getInt64(offset + 8));
  }

  /// Reads a uint128 (fixext 16, code 0x16).
  Uint128? readUint128() {
    final offset = _readFixext(_fixext16, _extUint128);
    return offset < 0
        ? null
        : Uint128.fromParts(_data.getInt64(offset), _data.getInt64(offset + 8));
  }

  /// Reads a binary16 (fixext 2, code 0x18); NaN and the infinities are refused.
  Float16? readBinary16() {
    final offset = _readFixext(_fixext2, _extBinary16);
    if (offset < 0) {
      return null;
    }
    final bits = _data.getUint16(offset);
    return (bits & 0x7c00) == 0x7c00
        ? _fail(WireReason.nonFinite)
        : Float16.fromBits(bits);
  }

  /// Reads a binary32 (float 32); NaN and the infinities are refused.
  Float32? readBinary32() {
    final offset = _readMarked(_float32, 4);
    if (offset < 0) {
      return null;
    }
    final bits = _data.getUint32(offset);
    return (bits & 0x7f800000) == 0x7f800000
        ? _fail(WireReason.nonFinite)
        : Float32.fromBits(bits);
  }

  /// Reads a binary64 (float 64); NaN and the infinities are refused.
  double? readBinary64() {
    final offset = _readMarked(_float64, 8);
    if (offset < 0) {
      return null;
    }
    final value = _data.getFloat64(offset);
    return value.isFinite ? value : _fail(WireReason.nonFinite);
  }

  /// Reads a binary128 (fixext 16, code 0x17); NaN and the infinities are refused.
  Float128? readBinary128() {
    final offset = _readFixext(_fixext16, _extBinary128);
    if (offset < 0) {
      return null;
    }
    final value = Float128.fromParts(
      _data.getInt64(offset),
      _data.getInt64(offset + 8),
    );
    return value.isFinite ? value : _fail(WireReason.nonFinite);
  }

  /// Reads a decimal32 (fixext 4, code 0x14) in the BID layout; every non-canonical pattern is
  /// refused.
  Decimal32? readDecimal32() {
    final offset = _readFixext(_fixext4, _extDecimal32);
    if (offset < 0) {
      return null;
    }
    final bits = _data.getUint32(offset);
    final reason = validateDecimal32(bits);
    return reason == WireReason.none ? Decimal32.fromBits(bits) : _fail(reason);
  }

  /// Reads a decimal64 (fixext 8, code 0x13) in the BID layout; every non-canonical pattern is
  /// refused.
  Decimal64? readDecimal64() {
    final offset = _readFixext(_fixext8, _extDecimal64);
    if (offset < 0) {
      return null;
    }
    final bits = _data.getInt64(offset);
    final reason = validateDecimal64(bits);
    return reason == WireReason.none ? Decimal64.fromBits(bits) : _fail(reason);
  }

  /// Reads a decimal128 (fixext 16, code 0x12) in the BID layout; every non-canonical pattern is
  /// refused.
  Decimal128? readDecimal128() {
    final offset = _readFixext(_fixext16, _extDecimal128);
    if (offset < 0) {
      return null;
    }
    final hi = _data.getInt64(offset);
    final lo = _data.getInt64(offset + 8);
    final reason = validateDecimal128(hi, lo);
    return reason == WireReason.none
        ? Decimal128.fromBits(hi, lo)
        : _fail(reason);
  }

  /// Reads a boolean (`c2` or `c3`).
  bool? readBoolean() {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final marker = _input[_position];
    if (marker != _false && marker != _true) {
      _failOther(marker);
      return null;
    }
    _position++;
    return marker == _true;
  }

  /// Looks at a nullable slot (OT-WIRE-550): consumes the nil (`c0`) and returns true when it is
  /// next, and returns false and leaves the bytes for the inner kind's reader when anything else is.
  /// Returns false and refuses with `under-read` when no byte is left.
  bool consumeNull() {
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] != _nil) {
      return false;
    }
    _position++;
    return true;
  }

  /// Reads a string: a `str` in its shortest header whose payload is well-formed UTF-8
  /// (OT-WIRE-014).
  String? readString() => _readStringPayload()
      ? decodeUtf8(_input, _payloadStart, _payloadEnd)
      : null;

  /// Reads bytes: a `bin` in its shortest header. The result is a copy.
  Uint8List? readBytes() {
    final length = _readLength(0, 0, _bin8, _bin16, _bin32);
    if (length < 0) {
      return null;
    }
    if (length > _input.length - _position) {
      return _fail(WireReason.underRead);
    }
    final bytes = Uint8List.fromList(
      Uint8List.sublistView(_input, _position, _position + length),
    );
    _position += length;
    return bytes;
  }

  /// Reads a uuid (fixext 16, code 0x11, 16 bytes in RFC 9562 order) as the `UuidValue` of
  /// `package:uuid` that holds the canonical lowercase text of those bytes (OT-WIRE-404).
  UuidValue? readUuid() {
    final offset = _readFixext(_fixext16, _extUuid);
    return offset < 0
        ? null
        : UuidValue.raw(
            uuidTextOf(_data.getInt64(offset), _data.getInt64(offset + 8)),
          );
  }

  /// Reads a uri: a `str` in its shortest header (OT-WIRE-420) whose payload is the text of an absolute URI with an
  /// authority, as the [UriValue] that holds that text. The faults of one token are judged in the order of
  /// OT-WIRE-421: the header, a declared length above 8,192 bytes (`too-long`, before any payload byte is read),
  /// invalid UTF-8, then the grammar (`non-canonical-text`).
  UriValue? readUri() {
    if (!_readStringPayload(maxLength: maxUriTextBytes)) {
      return null;
    }
    return uriValueOfText(decodeUtf8(_input, _payloadStart, _payloadEnd)) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a date: a `str` holding `yyyy-MM-dd` (OT-WIRE-412, OT-WIRE-414).
  LocalDate? readDate() {
    if (!_readStringPayload()) {
      return null;
    }
    return parseDateText(_input, _payloadStart, _payloadEnd) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a time of day: a `str` holding `HH:mm:ss.ffffff` (OT-WIRE-413, OT-WIRE-414).
  LocalTime? readTime() {
    if (!_readStringPayload()) {
      return null;
    }
    return parseTimeText(_input, _payloadStart, _payloadEnd) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a date and time: a `str` holding the strict RFC 3339 text with its offset (OT-WIRE-410,
  /// OT-WIRE-411, OT-WIRE-414).
  OffsetDateTime? readDateTime() {
    if (!_readStringPayload()) {
      return null;
    }
    final result = parseDateTimeText(_input, _payloadStart, _payloadEnd);
    return result.value ?? _fail(result.reason);
  }

  /// Reads the header of a list (`array`) in its shortest form and opens one level of nesting.
  /// Read exactly the returned number of items, then call [endContainer].
  ///
  /// A count that needs more bytes than remain (one per item) is `under-read` before the caller
  /// allocates anything (OT-WIRE-601); the 65th level is `depth`, before its contents (OT-WIRE-600).
  int? readArrayHeader() => _readContainerHeader(0x90, 16, 0xdc, 0xdd, 1);

  /// Reads the header of a map (`map`) in its shortest form and opens one level of nesting. Read
  /// exactly the returned number of entries, each a [readMapKey] and a value, then call
  /// [endContainer]. A count needs two bytes per entry; the refusals are those of [readArrayHeader].
  int? readMapHeader() {
    final count = _readContainerHeader(0x80, 16, 0xde, 0xdf, 2);
    if (count != null) {
      _previousKeys?[_depth] = null;
    }
    return count;
  }

  /// Reads the key of a map entry: a `str`, in ascending order of the keys' UTF-8 bytes
  /// (OT-WIRE-511). A key equal to the one before it is `duplicate-key`, a lower one `unsorted-key`.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not an input.
  String? readMapKey() {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    final key = readString();
    if (key == null) {
      return null;
    }
    final previous = _previousKey();
    if (previous != null) {
      final order = MapKeyOrder.compare(previous, key);
      if (order == 0) {
        return _fail(WireReason.duplicateKey);
      }
      if (order > 0) {
        return _fail(WireReason.unsortedKey);
      }
    }
    _previousKeys![_depth] = key;
    return key;
  }

  /// Reads the key of an entry of a map whose keys are uuids (OT-WIRE-513): a `fixext 16` with code
  /// 0x11, judged as a uuid is (`wrong-type` for a `str`, an integer or `bin`, `null-not-allowed` for
  /// `c0`, `ext-mismatch` for another code, `length` for another width, `under-read`), then in
  /// strictly ascending order of the 16 bytes, which is the order of the canonical texts: a key equal
  /// to the one before it is `duplicate-key`, a lower one `unsorted-key`.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not an input.
  UuidValue? readMapUuidKey() {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    final key = readUuid();
    if (key == null) {
      return null;
    }
    final previous = _previousKey();
    if (previous != null) {
      // The canonical lowercase texts of two uuids are as long as each other, with the hyphens in the
      // same places, so the first difference is one hex digit, and the digits ascend as their values.
      final order = previous.compareTo(key.uuid);
      if (order == 0) {
        return _fail(WireReason.duplicateKey);
      }
      if (order > 0) {
        return _fail(WireReason.unsortedKey);
      }
    }
    _previousKeys![_depth] = key.uuid;
    return key;
  }

  /// The last key read at the open map level, or null before the first.
  String? _previousKey() =>
      (_previousKeys ??= List<String?>.filled(maxWireDepth + 1, null))[_depth];

  /// Closes the list or map that the last unclosed [readArrayHeader] or [readMapHeader] opened.
  ///
  /// Throws a [StateError] when none is open: that is a caller bug, not an input.
  void endContainer() {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    _previousKeys?[_depth] = null;
    _depth--;
  }

  /// Reads the header of an object of a declared type (OT-WIRE-520): an `array` of exactly
  /// [memberCount] items, one per member in position order (OT-WIRE-523, OT-WIRE-524), and opens one
  /// level of nesting. Read the members in turn, each with its own reader (a nullable one starts with
  /// [consumeNull]), then call [endContainer]. A type without members has the header `90`.
  ///
  /// Returns false after a refusal. The header checks come first (`under-read`, `non-shortest`, an
  /// `array` longer than the bytes left, then `depth`, OT-WIRE-007, 601, 603), then the count: fewer
  /// than [memberCount] items is `missing-member`, more is `unknown-member`, and no item is read or
  /// skipped (OT-WIRE-521). Another token is `wrong-type`, a `map` included, and `c0` is
  /// `null-not-allowed`.
  bool beginObject(int memberCount) {
    final count = readArrayHeader();
    if (count == null) {
      return false;
    }
    if (count != memberCount) {
      _fail(
        count < memberCount
            ? WireReason.missingMember
            : WireReason.unknownMember,
      );
      return false;
    }
    return true;
  }

  /// Reads the header and the tag of a union value (OT-WIRE-530, OT-WIRE-531): an `array` of 1 + N
  /// items whose first is the case tag, the rank of the case id among the union's case ids by UTF-8
  /// bytes, in the uint family. Opens one level of nesting; read the N members of the case in turn,
  /// then call [endContainer].
  ///
  /// [memberCounts] holds the number of members of each case, indexed by tag. Returns the tag, or null
  /// after a refusal. After the header checks of [beginObject], an empty array, a tag token that is
  /// no integer and a tag that names no case in [memberCounts] (a negative one included) are
  /// `union-tag`; a tag that is cut or not shortest is refused for that reason. Then the count: fewer
  /// than the N of the case is `missing-member`, more is `unknown-member`. Another token than an
  /// `array` is `wrong-type`.
  int? readUnionStart(List<int> memberCounts) {
    final count = readArrayHeader();
    if (count == null) {
      return null;
    }
    if (count == 0) {
      return _fail(WireReason.unionTag);
    }
    // The header check of 601 left at least one byte, the first of the tag.
    final marker = _input[_position];
    if (!_isIntegerMarker(marker)) {
      return _fail(
        marker == _neverUsed ? WireReason.syntax : WireReason.unionTag,
      );
    }
    if (!_readIntegerToken()) {
      return null;
    }
    if (_negative || _magnitude < 0 || _magnitude >= memberCounts.length) {
      return _fail(WireReason.unionTag);
    }
    final tag = _magnitude;
    final members = count - 1;
    final declared = memberCounts[tag];
    if (members != declared) {
      return _fail(
        members < declared
            ? WireReason.missingMember
            : WireReason.unknownMember,
      );
    }
    return tag;
  }

  /// Reads one value of the `json` kind (OT-WIRE-540): a MessagePack value tree of `nil`, `c2` / `c3`,
  /// the int family within int64, `cb`, `str`, `array` and `map`, whole. The keys of a map are unique
  /// and ascend by their UTF-8 bytes (`duplicate-key`, `unsorted-key`, OT-WIRE-512), and every array
  /// and map is a level of nesting (`depth`, OT-WIRE-600).
  ///
  /// An integer above int64 is `range`. A float that is NaN or an infinity is `non-finite`, one that
  /// holds an integer within int64 (`cb 3ff0000000000000`, negative zero too) is `integral-double`
  /// (OT-WIRE-541), and one that holds an integer of magnitude 2^63 or more is `range`: the writer
  /// refuses it (OT-WIRE-542), so a reader that took it would break `write(read(bytes)) == bytes`
  /// (OT-WIRE-001). `bin`, every ext and a float 32 are `wrong-type`; `c1` is `syntax`. Returns null
  /// after a refusal.
  JsonValue? readJsonValue() {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final marker = _input[_position];
    if (_isIntegerMarker(marker)) {
      final value = readInt64();
      return value == null ? null : JsonInteger(value);
    }
    switch (marker) {
      case _nil:
        _position++;
        return JsonNull.instance;
      case _false || _true:
        final value = readBoolean();
        return value == null ? null : JsonBoolean(value);
      case _float64:
        final value = readBinary64();
        if (value == null) {
          return null;
        }
        final refusal = jsonNumberRefusal(value);
        return refusal == null ? JsonNumber(value) : _fail(refusal);
      case >= 0xa0 && <= 0xbf || _str8 || _str16 || _str32:
        final value = readString();
        return value == null ? null : JsonString(value);
      case >= 0x90 && <= 0x9f || 0xdc || 0xdd:
        return _readJsonArray();
      case >= 0x80 && <= 0x8f || 0xde || 0xdf:
        return _readJsonObject();
      default:
        _failOther(marker);
        return null;
    }
  }

  JsonValue? _readJsonArray() {
    final count = readArrayHeader();
    if (count == null) {
      return null;
    }
    final items = <JsonValue>[];
    for (var i = 0; i < count; i++) {
      final item = readJsonValue();
      if (item == null) {
        return null;
      }
      items.add(item);
    }
    endContainer();
    return JsonArray(items);
  }

  JsonValue? _readJsonObject() {
    final count = readMapHeader();
    if (count == null) {
      return null;
    }
    final entries = <MapEntry<String, JsonValue>>[];
    for (var i = 0; i < count; i++) {
      final key = readMapKey();
      final value = key == null ? null : readJsonValue();
      if (value == null) {
        return null;
      }
      entries.add(MapEntry(key!, value));
    }
    endContainer();
    return JsonObject(entries);
  }

  /// Whether [marker] starts a token of the int family: a fixint, uint 8 to 64 or int 8 to 64.
  static bool _isIntegerMarker(int marker) =>
      marker <= 0x7f || marker >= 0xe0 || (marker >= 0xcc && marker <= 0xd3);

  /// Records a refusal that the caller found by judging a value this reader returned, such as an enum
  /// value that no member declares (`WireEnums.checkEnum`). The reader is finished from here on, like
  /// after any refusal, and [reason] keeps the first one. Returns null, so a read of a nullable value
  /// can `return reader.refuse(...)`.
  ///
  /// Throws an [ArgumentError] for [WireReason.none]: a refusal has a reason.
  Null refuse(WireReason reason) {
    if (reason == WireReason.none) {
      throw ArgumentError.value(reason, 'reason', 'a refusal has a reason');
    }
    return _fail(reason);
  }

  /// Records the refusal and returns null, so a read can `return _fail(...)`.
  Null _fail(WireReason reason) {
    if (_reason == WireReason.none) {
      _reason = reason;
    }
    return null;
  }

  /// The reason for a token that is not the slot's format and not an ext: `c1` is never valid
  /// MessagePack, nil is a null in a slot that is not nullable, and everything else is another type.
  void _failOther(int marker) {
    _fail(
      marker == _neverUsed
          ? WireReason.syntax
          : (marker == _nil ? WireReason.nullNotAllowed : WireReason.wrongType),
    );
  }

  bool get _finished => _reason != WireReason.none;

  /// Reads one integer token of the int family in its shortest form into [_negative] and
  /// [_magnitude]. A token longer than its value needs is refused before any range is judged.
  bool _readIntegerToken() {
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    final marker = _input[_position];
    if (marker <= 0x7f) {
      _negative = false;
      _magnitude = marker;
      _position++;
      return true;
    }
    if (marker >= 0xe0) {
      _negative = true;
      _magnitude = 0x100 - marker;
      _position++;
      return true;
    }
    final int length;
    switch (marker) {
      case 0xcc:
        length = 2;
        if (!_hasBytes(length)) {
          return false;
        }
        _negative = false;
        _magnitude = _input[_position + 1];
        if (_magnitude <= 0x7f) {
          _fail(WireReason.nonShortest);
          return false;
        }
      case 0xcd:
        length = 3;
        if (!_hasBytes(length)) {
          return false;
        }
        _negative = false;
        _magnitude = _data.getUint16(_position + 1);
        if (_magnitude <= 0xff) {
          _fail(WireReason.nonShortest);
          return false;
        }
      case 0xce:
        length = 5;
        if (!_hasBytes(length)) {
          return false;
        }
        _negative = false;
        _magnitude = _data.getUint32(_position + 1);
        if (_magnitude <= 0xffff) {
          _fail(WireReason.nonShortest);
          return false;
        }
      case 0xcf:
        length = 9;
        if (!_hasBytes(length)) {
          return false;
        }
        _negative = false;
        _magnitude = _data.getInt64(_position + 1);
        if (_magnitude >= 0 && _magnitude <= 0xffffffff) {
          _fail(WireReason.nonShortest);
          return false;
        }
      case 0xd0:
        length = 2;
        if (!_hasBytes(length)) {
          return false;
        }
        final value = _data.getInt8(_position + 1);
        if (value >= -32) {
          _fail(WireReason.nonShortest);
          return false;
        }
        _negative = true;
        _magnitude = -value;
      case 0xd1:
        length = 3;
        if (!_hasBytes(length)) {
          return false;
        }
        final value = _data.getInt16(_position + 1);
        if (value >= -128) {
          _fail(WireReason.nonShortest);
          return false;
        }
        _negative = true;
        _magnitude = -value;
      case 0xd2:
        length = 5;
        if (!_hasBytes(length)) {
          return false;
        }
        final value = _data.getInt32(_position + 1);
        if (value >= -32768) {
          _fail(WireReason.nonShortest);
          return false;
        }
        _negative = true;
        _magnitude = -value;
      case 0xd3:
        length = 9;
        if (!_hasBytes(length)) {
          return false;
        }
        final value = _data.getInt64(_position + 1);
        if (value >= -2147483648) {
          _fail(WireReason.nonShortest);
          return false;
        }
        _negative = true;
        _magnitude = 0 - value;
      default:
        _failOther(marker);
        return false;
    }
    _position += length;
    return true;
  }

  /// Whether [count] bytes are left at the position; a short input is `under-read`.
  bool _hasBytes(int count) {
    if (_input.length - _position < count) {
      _fail(WireReason.underRead);
      return false;
    }
    return true;
  }

  int? _readSignedNarrow(int maxPositive, int maxNegativeMagnitude) {
    if (!_readIntegerToken()) {
      return null;
    }
    if (_negative) {
      return _magnitude < 0 || _magnitude > maxNegativeMagnitude
          ? _fail(WireReason.range)
          : -_magnitude;
    }
    return _magnitude < 0 || _magnitude > maxPositive
        ? _fail(WireReason.range)
        : _magnitude;
  }

  int? _readUnsignedNarrow(int max) {
    if (!_readIntegerToken()) {
      return null;
    }
    return _negative || _magnitude < 0 || _magnitude > max
        ? _fail(WireReason.range)
        : _magnitude;
  }

  /// Reads a marker followed by a fixed payload (float 32 or float 64); returns the offset of the
  /// payload, or -1 after a refusal.
  int _readMarked(int marker, int payloadLength) {
    if (_finished) {
      return -1;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return -1;
    }
    final first = _input[_position];
    if (first != marker) {
      _failOther(first);
      return -1;
    }
    if (!_hasBytes(1 + payloadLength)) {
      return -1;
    }
    final offset = _position + 1;
    _position += 1 + payloadLength;
    return offset;
  }

  /// Reads a fixext of the slot's width and ext code (OT-WIRE-012) and returns the offset of its
  /// payload, or -1 after a refusal. Another code is `ext-mismatch`, the right code in another
  /// width is `length`, and the formats the protocol never uses (fixext 1, ext 8, 16 and 32) are
  /// `ext-mismatch`. The header decides before the payload is looked at.
  int _readFixext(int marker, int code) {
    if (_finished) {
      return -1;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return -1;
    }
    final first = _input[_position];
    if (first >= _fixext2 && first <= _fixext16) {
      if (!_hasBytes(2)) {
        return -1;
      }
      if (_input[_position + 1] != code) {
        _fail(WireReason.extMismatch);
        return -1;
      }
      if (first != marker) {
        _fail(WireReason.length);
        return -1;
      }
      final length = 1 << (first - 0xd4);
      if (!_hasBytes(2 + length)) {
        return -1;
      }
      final offset = _position + 2;
      _position += 2 + length;
      return offset;
    }
    if (first == 0xc7 || first == 0xc8 || first == 0xc9 || first == 0xd4) {
      _fail(WireReason.extMismatch);
    } else {
      _failOther(first);
    }
    return -1;
  }

  /// Reads the header of a `str` and its payload, which is well-formed UTF-8, into [_payloadStart]
  /// and [_payloadEnd]. A payload longer than the bytes left is `under-read`, judged before the
  /// bytes are decoded. A declared length above [maxLength] (a kind with a bound) is `too-long`, judged after
  /// that and before any payload byte is read.
  bool _readStringPayload({int? maxLength}) {
    final length = _readLength(0xa0, 32, _str8, _str16, _str32);
    if (length < 0) {
      return false;
    }
    if (length > _input.length - _position) {
      _fail(WireReason.underRead);
      return false;
    }
    if (maxLength != null && length > maxLength) {
      _fail(WireReason.tooLong);
      return false;
    }
    if (!isWellFormedUtf8(_input, _position, _position + length)) {
      _fail(WireReason.invalidUtf8);
      return false;
    }
    _payloadStart = _position;
    _payloadEnd = _position + length;
    _position = _payloadEnd;
    return true;
  }

  int? _readContainerHeader(
    int fixBase,
    int fixCount,
    int marker16,
    int marker32,
    int bytesPerItem,
  ) {
    final length = _readLength(fixBase, fixCount, 0, marker16, marker32);
    if (length < 0) {
      return null;
    }
    if (length > (_input.length - _position) ~/ bytesPerItem) {
      return _fail(WireReason.underRead);
    }
    if (_depth >= maxWireDepth) {
      return _fail(WireReason.depth);
    }
    _depth++;
    return length;
  }

  /// Reads the header of a `str`, `bin`, `array` or `map` and returns the length it declares, or -1
  /// after a refusal. The shortest header that holds the length is the only one accepted
  /// (OT-WIRE-011): a fix form for the [fixCount] lengths from 0, then the 8 bit form when the
  /// family has one ([marker8] is 0 when it has not), then 16 and 32 bits.
  int _readLength(
    int fixBase,
    int fixCount,
    int marker8,
    int marker16,
    int marker32,
  ) {
    if (_finished) {
      return -1;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return -1;
    }
    final marker = _input[_position];
    if (fixCount > 0 && marker >= fixBase && marker < fixBase + fixCount) {
      _position++;
      return marker - fixBase;
    }
    final int headerLength;
    final int shortest;
    if (marker8 != 0 && marker == marker8) {
      headerLength = 2;
      shortest = fixCount;
    } else if (marker == marker16) {
      headerLength = 3;
      shortest = marker8 != 0 ? 256 : fixCount;
    } else if (marker == marker32) {
      headerLength = 5;
      shortest = 65536;
    } else {
      _failOther(marker);
      return -1;
    }
    if (!_hasBytes(headerLength)) {
      return -1;
    }
    final declared = headerLength == 2
        ? _input[_position + 1]
        : (headerLength == 3
              ? _data.getUint16(_position + 1)
              : _data.getUint32(_position + 1));
    if (declared < shortest) {
      _fail(WireReason.nonShortest);
      return -1;
    }
    _position += headerLength;
    return declared;
  }
}
