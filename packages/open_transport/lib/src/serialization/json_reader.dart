// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:uuid/uuid_value.dart';

import 'base64_text.dart';
import 'decimal128.dart';
import 'decimal32.dart';
import 'decimal64.dart';
import 'exact_integers.dart';
import 'float128.dart';
import 'float16.dart';
import 'float32.dart';
import 'int128.dart';
import 'json_number_reader.dart';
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

const int _quote = 0x22;
const int _backslash = 0x5c;
const int _comma = 0x2c;
const int _colon = 0x3a;
const int _minus = 0x2d;
const int _openBracket = 0x5b;
const int _closeBracket = 0x5d;
const int _openBrace = 0x7b;
const int _closeBrace = 0x7d;

/// A strict JSON reader over one body, for every kind: one RFC 8259 text in UTF-8, with no byte
/// order mark and no whitespace anywhere outside strings (design lock D16), strings in the canonical
/// form of OT-WIRE-022.
///
/// It has the shape of `MessagePackReader`: every read either returns the value, or returns null and
/// sets [reason] to the one reason the bytes are refused, and after a refusal the reader is finished
/// (later reads return null and [reason] keeps the first refusal). A read never throws for malformed
/// input. A number is cut out as the exact bytes of its token and judged by the [JsonNumberReader]
/// of the slot's kind (OT-WIRE-025); the reader never builds a `double` or an `int` to decide.
///
/// Strings are scanned in text order, so the first fault decides: a raw control character is
/// `syntax`, an escape the writer would not write is `non-canonical-text` (a backslash that starts no
/// JSON escape is `syntax`), bytes that are not UTF-8 are `invalid-utf8`, and a text that ends first
/// is `under-read`.
final class JsonReader {
  /// Starts reading at the first byte of [input], the JSON text of one body.
  ///
  /// Throws an [UnsupportedError] on a platform without an exact 64-bit `int` (dart2js).
  JsonReader(Uint8List input) : _input = input {
    ensureExactIntegers();
  }

  final Uint8List _input;
  final JsonNumberReader _numbers = JsonNumberReader();
  int _position = 0;
  WireReason _reason = WireReason.none;

  // The open lists and maps, and the last key read at each level of a map (null before the first).
  int _depth = 0;
  List<String?>? _previousKeys;

  // The last string token scanned: the bytes between its quotes, and whether it held an escape.
  int _textStart = 0;
  int _textEnd = 0;
  bool _textEscaped = false;

  /// The reason of the first refusal, or [WireReason.none] while every read has succeeded.
  WireReason get reason => _reason;

  /// The number of bytes consumed.
  int get position => _position;

  /// The number of bytes not yet consumed.
  int get remaining => _input.length - _position;

  /// Checks that the text ended with its value. A byte after the value, whitespace included, is
  /// `syntax`, not `trailing-bytes` (a JSON text has no body framing of its own).
  ///
  /// Returns [WireReason.none] or the reason of the first refusal.
  WireReason finish() {
    if (_reason == WireReason.none && _position != _input.length) {
      _reason = WireReason.syntax;
    }
    return _reason;
  }

  /// Reads an int8.
  int? readInt8() => _readNumber(_numbers.parseInt8);

  /// Reads an int16.
  int? readInt16() => _readNumber(_numbers.parseInt16);

  /// Reads an int32.
  int? readInt32() => _readNumber(_numbers.parseInt32);

  /// Reads an int64.
  int? readInt64() => _readNumber(_numbers.parseInt64);

  /// Reads a duration: an int64 count of microseconds.
  Duration? readDuration() => _readNumber(_numbers.parseDuration);

  /// Reads a uint8.
  int? readUint8() => _readNumber(_numbers.parseUint8);

  /// Reads a uint16.
  int? readUint16() => _readNumber(_numbers.parseUint16);

  /// Reads a uint32.
  int? readUint32() => _readNumber(_numbers.parseUint32);

  /// Reads a uint64.
  Uint64? readUint64() => _readNumber(_numbers.parseUint64);

  /// Reads an int128.
  Int128? readInt128() => _readNumber(_numbers.parseInt128);

  /// Reads a uint128.
  Uint128? readUint128() => _readNumber(_numbers.parseUint128);

  /// Reads a binary16 in its shortest-digits text.
  Float16? readBinary16() => _readNumber(_numbers.parseBinary16);

  /// Reads a binary32 in its shortest-digits text.
  Float32? readBinary32() => _readNumber(_numbers.parseBinary32);

  /// Reads a binary64 in its shortest-digits text.
  double? readBinary64() => _readNumber(_numbers.parseBinary64);

  /// Reads a binary128 in its shortest-digits text.
  Float128? readBinary128() => _readNumber(_numbers.parseBinary128);

  /// Reads a decimal32 in its to-scientific-string text; a negative zero is refused.
  Decimal32? readDecimal32() => _readNumber(_numbers.parseDecimal32);

  /// Reads a decimal64 in its to-scientific-string text; a negative zero is refused.
  Decimal64? readDecimal64() => _readNumber(_numbers.parseDecimal64);

  /// Reads a decimal128 in its to-scientific-string text; a negative zero is refused.
  Decimal128? readDecimal128() => _readNumber(_numbers.parseDecimal128);

  /// Reads `true` or `false`.
  bool? readBoolean() {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final first = _input[_position];
    if (first != 0x74 && first != 0x66) {
      _failOther(first);
      return null;
    }
    final value = first == 0x74;
    final literal = value ? 'true' : 'false';
    final reason = _matchLiteral(literal);
    if (reason != WireReason.none) {
      return _fail(reason);
    }
    _position += literal.length;
    return value;
  }

  /// Looks at a nullable slot (OT-WIRE-550): consumes `null` and returns true when it is next, and
  /// returns false and leaves the bytes for the inner kind's reader when anything else is. Returns
  /// false and refuses with `under-read` when no byte is left, or with `syntax` for a `n` that is
  /// not `null`.
  bool consumeNull() {
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] != 0x6e) {
      return false;
    }
    final reason = _matchLiteral('null');
    if (reason != WireReason.none) {
      _fail(reason);
      return false;
    }
    _position += 4;
    return true;
  }

  /// Reads a string in the canonical form of OT-WIRE-022: well-formed UTF-8, only the canonical
  /// escapes.
  String? readString() => _scanString() ? _decodeScanned() : null;

  /// Reads bytes: a string of padded standard base64 with zero unused bits and nothing else in it
  /// (OT-WIRE-403).
  Uint8List? readBytes() {
    if (!_scanPlainText()) {
      return null;
    }
    return base64DecodeStrict(_input, _textStart, _textEnd) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a uuid: the lowercase RFC 9562 text (OT-WIRE-405), as the `UuidValue` of `package:uuid`.
  UuidValue? readUuid() {
    if (!_scanPlainText()) {
      return null;
    }
    return isCanonicalUuidText(_input, _textStart, _textEnd)
        ? UuidValue.raw(String.fromCharCodes(_input, _textStart, _textEnd))
        : _fail(WireReason.nonCanonicalText);
  }

  /// Reads a uri: a string (OT-WIRE-420) that holds the text of an absolute URI with an authority, as the
  /// [UriValue] that holds that text. The first fault in the bytes of the string decides (OT-WIRE-421): then an
  /// escape of any kind is `non-canonical-text`, a text of more than 8,192 bytes is `too-long`, and a text
  /// outside the grammar is `non-canonical-text`.
  UriValue? readUri() {
    if (!_scanPlainText()) {
      return null;
    }
    if (_textEnd - _textStart > maxUriTextBytes) {
      return _fail(WireReason.tooLong);
    }
    return uriValueOfText(decodeUtf8(_input, _textStart, _textEnd)) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a date: `yyyy-MM-dd` (OT-WIRE-412).
  LocalDate? readDate() {
    if (!_scanPlainText()) {
      return null;
    }
    return parseDateText(_input, _textStart, _textEnd) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a time of day: `HH:mm:ss.ffffff` (OT-WIRE-413).
  LocalTime? readTime() {
    if (!_scanPlainText()) {
      return null;
    }
    return parseTimeText(_input, _textStart, _textEnd) ??
        _fail(WireReason.nonCanonicalText);
  }

  /// Reads a date and time: strict RFC 3339 text with its offset (OT-WIRE-410, OT-WIRE-411).
  OffsetDateTime? readDateTime() {
    if (!_scanPlainText()) {
      return null;
    }
    final result = parseDateTimeText(_input, _textStart, _textEnd);
    return result.value ?? _fail(result.reason);
  }

  /// Reads the `[` of a list and opens one level of nesting. Returns true when the list has items:
  /// read the first, then call [readArrayNext] after every item. Returns false for an empty list,
  /// which is closed here. The 65th level is `depth`, before its contents (OT-WIRE-600).
  bool? readArrayStart() => _readContainerStart(_openBracket, _closeBracket);

  /// Reads the `,` or `]` that follows a list item: true after a comma, false when the list has
  /// ended and been closed.
  bool? readArrayNext() => _readContainerNext(_closeBracket);

  /// Reads the `{` of a map, whose keys are data, and opens one level of nesting (an object of a
  /// declared type starts with [beginObject]). Returns true when the map has entries:
  /// read the first key with [readMapKey], then its value, then call [readObjectNext] after every
  /// entry. Returns false for an empty map, which is closed here. The 65th level is `depth`.
  bool? readObjectStart() => _readContainerStart(_openBrace, _closeBrace);

  /// Reads the `,` or `}` that follows an entry: true after a comma, false when the map has ended
  /// and been closed.
  bool? readObjectNext() => _readContainerNext(_closeBrace);

  /// Reads the key of a map entry and its `:`. Keys are strings in ascending order of their UTF-8
  /// bytes (OT-WIRE-511), judged before the colon: a key equal to the one before it is
  /// `duplicate-key`, a lower one `unsorted-key`.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not an input.
  String? readMapKey() {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    if (_input[_position] != _quote) {
      // A key that is not a string is not JSON at all.
      return _fail(WireReason.syntax);
    }
    if (!_scanString()) {
      return null;
    }
    final key = _decodeScanned();
    final keys = _previousKeys ??= List<String?>.filled(maxWireDepth + 1, null);
    final previous = keys[_depth];
    if (previous != null) {
      final order = MapKeyOrder.compare(previous, key);
      if (order == 0) {
        return _fail(WireReason.duplicateKey);
      }
      if (order > 0) {
        return _fail(WireReason.unsortedKey);
      }
    }
    if (!_readColon()) {
      return null;
    }
    keys[_depth] = key;
    return key;
  }

  /// Reads the key of an entry of a map whose keys are uuids and its `:` (OT-WIRE-513). The key is
  /// judged as a uuid is: a string that is not the canonical lowercase text, or holds an escape, is
  /// `non-canonical-text`, and a token that is not a string is `syntax`. Then it must ascend by its
  /// 16 bytes, which is the order of the canonical texts: a key equal to the one before it is
  /// `duplicate-key`, a lower one `unsorted-key`. Both are judged before the colon.
  ///
  /// Throws a [StateError] when no map is open: that is a caller bug, not an input.
  UuidValue? readMapUuidKey() {
    if (_depth == 0) {
      throw StateError('No list or map is open.');
    }
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    if (_input[_position] != _quote) {
      return _fail(WireReason.syntax);
    }
    final key = readUuid();
    if (key == null) {
      return null;
    }
    final keys = _previousKeys ??= List<String?>.filled(maxWireDepth + 1, null);
    final previous = keys[_depth];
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
    if (!_readColon()) {
      return null;
    }
    keys[_depth] = key.uuid;
    return key;
  }

  /// Reads the `:` after a map key; false after a refusal.
  bool _readColon() {
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] != _colon) {
      _fail(WireReason.syntax);
      return false;
    }
    _position++;
    return true;
  }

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

  /// Reads the `{` of an object of a declared type (OT-WIRE-525) and opens one level of nesting;
  /// the 65th level is `depth`, before anything after the brace (OT-WIRE-600). Unlike
  /// [readObjectStart], which reads a map whose keys are data, the object stays open even when it is
  /// empty: read its members with [readMemberName] and close it with [endObject], also when the type
  /// has none.
  ///
  /// Returns false after a refusal: another token is `wrong-type`, and `null` is
  /// `null-not-allowed` (a nullable member calls [consumeNull] first).
  bool beginObject() {
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    final first = _input[_position];
    if (first != _openBrace) {
      _failOther(first);
      return false;
    }
    if (_depth >= maxWireDepth) {
      _fail(WireReason.depth);
      return false;
    }
    _position++;
    _depth++;
    _previousKeys?[_depth] = null;
    return true;
  }

  /// Reads the name of the member at [position] of an object opened with [beginObject], its comma
  /// before it, and its `:` after it (OT-WIRE-526). [names] are the wire names of the type's members
  /// in position order (OT-WIRE-523), as the generated code holds them: each matches
  /// `^[a-z][A-Za-z0-9]*$` (OT-WIRE-527).
  ///
  /// Call it for position 0, 1, ... in turn, each time the value of the member before has been read.
  /// It decides entry by entry, and the first fault in the text decides: a name with an escape is
  /// `escaped-name`, a name that no member of [names] has (a different case included) is
  /// `unknown-member`, a name declared at an earlier position is `duplicate-key`, one declared at a later
  /// position is `member-order`, and an object that ends here is `missing-member`. Returns false after
  /// a refusal.
  ///
  /// Throws a [StateError] when no object is open: that is a caller bug, not an input.
  bool readMemberName(List<String> names, int position) {
    _requireOpen();
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] == _closeBrace) {
      _fail(WireReason.missingMember);
      return false;
    }
    if (!_scanEntryName()) {
      return false;
    }
    final expected = names[position];
    if (!_textIs(expected)) {
      final index = names.indexOf(_decodeScanned());
      _fail(
        index < 0
            ? WireReason.unknownMember
            : index < position
            ? WireReason.duplicateKey
            : WireReason.memberOrder,
      );
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] != _colon) {
      _fail(WireReason.syntax);
      return false;
    }
    _position++;
    return true;
  }

  /// Reads the `}` that closes an object opened with [beginObject], after the last of its [names]
  /// has been read. An entry before the `}` is one the type does not take: a name it does not declare
  /// is `unknown-member`, a declared one a repeat (`duplicate-key`). Returns false after a refusal.
  ///
  /// Throws a [StateError] when no object is open: that is a caller bug, not an input.
  bool endObject(List<String> names) {
    _requireOpen();
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] == _closeBrace) {
      _position++;
      _previousKeys?[_depth] = null;
      _depth--;
      return true;
    }
    if (_scanEntryName()) {
      _fail(
        names.contains(_decodeScanned())
            ? WireReason.duplicateKey
            : WireReason.unknownMember,
      );
    }
    return false;
  }

  /// Reads the `{`, the first key and its value of a union value (OT-WIRE-530, OT-WIRE-531) and opens
  /// one level of nesting. The first key must be `$type`, holding one of the [caseIds] as a string.
  /// Returns the index of that case in [caseIds], or null after a refusal: a value whose first key is
  /// another, or none, and a case id that is not declared (a string that is no valid case id included)
  /// are `union-tag`. The value of `$type` is a string slot (OT-WIRE-531): a token that is not a string
  /// is `wrong-type`, and `null` is `null-not-allowed`.
  ///
  /// Read the members of the case that follows as those of an object, with [readMemberName] and
  /// [endObject]; they take the comma that follows the tag themselves.
  int? readUnionStart(List<String> caseIds) {
    if (!beginObject()) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    if (_input[_position] == _closeBrace) {
      return _fail(WireReason.unionTag);
    }
    if (!_scanEntryName()) {
      return null;
    }
    if (!_textIs(r'$type')) {
      return _fail(WireReason.unionTag);
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    if (_input[_position] != _colon) {
      return _fail(WireReason.syntax);
    }
    _position++;
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final first = _input[_position];
    if (first != _quote) {
      return _fail(_otherTokenReason(first));
    }
    if (!_scanString()) {
      return null;
    }
    final index = caseIds.indexOf(_decodeScanned());
    return index < 0 ? _fail(WireReason.unionTag) : index;
  }

  /// Reads one value of the `json` kind (OT-WIRE-540): any token of a JSON tree, whole. Strings,
  /// arrays and objects follow their own rules (the canonical escapes, `[` and `{` as levels of
  /// nesting, keys unique and in ascending order of their UTF-8 bytes: `duplicate-key`,
  /// `unsorted-key`).
  ///
  /// A number without a fraction or an exponent is an integer in the int64 range (`range` outside it,
  /// `non-canonical-text` for `-0`); any other number is a binary64 in its shortest-digits text
  /// (`non-canonical-text` for `1.50`, `range` for an infinity and for a whole number of 2^63 or more
  /// such as `1e+21`, which the writer refuses, OT-WIRE-542). A float whose text is canonical is never
  /// an integer within int64, so `integral-double` cannot happen on JSON (it is a MessagePack and a
  /// writer refusal, OT-WIRE-541). Returns null after a refusal.
  JsonValue? readJsonValue() {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final first = _input[_position];
    switch (first) {
      case 0x6e:
        return consumeNull() ? JsonNull.instance : null;
      case 0x74 || 0x66:
        final value = readBoolean();
        return value == null ? null : JsonBoolean(value);
      case _quote:
        final value = readString();
        return value == null ? null : JsonString(value);
      case _openBracket:
        return _readJsonArray();
      case _openBrace:
        return _readJsonObject();
      case _minus || >= 0x30 && <= 0x39:
        return _readJsonNumber();
      default:
        _failOther(first);
        return null;
    }
  }

  /// Records the refusal and returns null, so a read can `return _fail(...)`.
  Null _fail(WireReason reason) {
    if (_reason == WireReason.none) {
      _reason = reason;
    }
    return null;
  }

  bool get _finished => _reason != WireReason.none;

  /// Cuts the next number token out (`-` or a digit, then digits and `.eE+-`) and has [parse]
  /// judge its bytes.
  T? _readNumber<T extends Object>(T? Function(Uint8List token) parse) {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final first = _input[_position];
    if (first != _minus && (first < 0x30 || first > 0x39)) {
      _failOther(first);
      return null;
    }
    final end = _numberEnd();
    final value = parse(Uint8List.sublistView(_input, _position, end));
    if (value == null) {
      return _fail(_numbers.reason);
    }
    _position = end;
    return value;
  }

  /// The index after the number token that starts at the position.
  int _numberEnd() {
    var end = _position + 1;
    while (end < _input.length && _isNumberByte(_input[end])) {
      end++;
    }
    return end;
  }

  /// Reads a number of a `json` tree: an integer when the token has no `.`, `e` or `E`, else a binary64.
  JsonValue? _readJsonNumber() {
    final end = _numberEnd();
    final token = Uint8List.sublistView(_input, _position, end);
    final isFloat = token.any((b) => b == 0x2e || b == 0x65 || b == 0x45);
    final JsonValue? value;
    if (isFloat) {
      final number = _numbers.parseBinary64(token);
      if (number != null && jsonNumberRefusal(number) == WireReason.range) {
        // A whole number of 2^63 or more in its exponent text (`1e+21`): the writer refuses it
        // (OT-WIRE-542), so a reader that took it would break `write(read(bytes)) == bytes`.
        return _fail(WireReason.range);
      }
      value = number == null ? null : JsonNumber(number);
    } else {
      final integer = _numbers.parseInt64(token);
      value = integer == null ? null : JsonInteger(integer);
    }
    if (value == null) {
      return _fail(_numbers.reason);
    }
    _position = end;
    return value;
  }

  JsonValue? _readJsonArray() {
    final items = <JsonValue>[];
    var more = readArrayStart();
    while (more != null && more) {
      final item = readJsonValue();
      if (item == null) {
        return null;
      }
      items.add(item);
      more = readArrayNext();
    }
    return more == null ? null : JsonArray(items);
  }

  JsonValue? _readJsonObject() {
    final entries = <MapEntry<String, JsonValue>>[];
    var more = readObjectStart();
    while (more != null && more) {
      final key = readMapKey();
      final value = key == null ? null : readJsonValue();
      if (value == null) {
        return null;
      }
      entries.add(MapEntry(key!, value));
      more = readObjectNext();
    }
    return more == null ? null : JsonObject(entries);
  }

  static bool _isNumberByte(int byte) =>
      (byte >= 0x30 && byte <= 0x39) ||
      byte == 0x2e ||
      byte == 0x65 ||
      byte == 0x45 ||
      byte == 0x2b ||
      byte == _minus;

  /// The refusal for a token that is not the slot's: a string, array, object, number, `true` or
  /// `false` is another type; `null` is a null in a slot that is not nullable; anything else is not
  /// JSON. A literal that the input ends inside is `under-read`.
  void _failOther(int first) => _fail(_otherTokenReason(first));

  WireReason _otherTokenReason(int first) {
    switch (first) {
      case _quote || _openBracket || _openBrace || _minus:
        return WireReason.wrongType;
      case >= 0x30 && <= 0x39:
        return WireReason.wrongType;
      case 0x74:
        return _literalReason('true', WireReason.wrongType);
      case 0x66:
        return _literalReason('false', WireReason.wrongType);
      case 0x6e:
        return _literalReason('null', WireReason.nullNotAllowed);
      default:
        return WireReason.syntax;
    }
  }

  WireReason _literalReason(String literal, WireReason whenMatched) {
    final reason = _matchLiteral(literal);
    return reason == WireReason.none ? whenMatched : reason;
  }

  /// Whether the input holds [literal] at the position: a prefix that the input ends in is
  /// `under-read`, anything else that differs is `syntax`.
  WireReason _matchLiteral(String literal) {
    final available = _input.length - _position;
    final count = available < literal.length ? available : literal.length;
    for (var i = 0; i < count; i++) {
      if (_input[_position + i] != literal.codeUnitAt(i)) {
        return WireReason.syntax;
      }
    }
    return count < literal.length ? WireReason.underRead : WireReason.none;
  }

  bool? _readContainerStart(int open, int close) {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final first = _input[_position];
    if (first != open) {
      _failOther(first);
      return null;
    }
    if (_depth >= maxWireDepth) {
      return _fail(WireReason.depth);
    }
    _position++;
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    if (_input[_position] == close) {
      _position++;
      return false;
    }
    _depth++;
    _previousKeys?[_depth] = null;
    return true;
  }

  bool? _readContainerNext(int close) {
    if (_finished) {
      return null;
    }
    if (_position >= _input.length) {
      return _fail(WireReason.underRead);
    }
    final next = _input[_position];
    if (next == _comma) {
      _position++;
      return true;
    }
    if (next != close) {
      return _fail(WireReason.syntax);
    }
    _position++;
    _previousKeys?[_depth] = null;
    _depth--;
    return false;
  }

  /// Scans a string that holds a kind's text (bytes, uuid, date and time): an escape in it is never
  /// canonical.
  bool _scanPlainText() {
    if (!_scanString()) {
      return false;
    }
    if (_textEscaped) {
      _fail(WireReason.nonCanonicalText);
      return false;
    }
    return true;
  }

  /// Scans one string token in text order into [_textStart], [_textEnd] and [_textEscaped], and
  /// moves past it; the first fault decides the reason. The name of an object member holds no escape
  /// at all (OT-WIRE-023): [name] makes a well-formed escape `escaped-name` instead of judging it
  /// against the canonical set.
  bool _scanString({bool name = false}) {
    if (_finished) {
      return false;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] != _quote) {
      _failOther(_input[_position]);
      return false;
    }
    final start = _position + 1;
    final end = _input.length;
    var i = start;
    var escaped = false;
    while (true) {
      if (i >= end) {
        _fail(WireReason.underRead);
        return false;
      }
      final current = _input[i];
      if (current == _quote) {
        break;
      }
      if (current < 0x20) {
        _fail(WireReason.syntax);
        return false;
      }
      if (current == _backslash) {
        final length = _checkEscape(i, name: name);
        if (length == 0) {
          return false;
        }
        escaped = true;
        i += length;
      } else if (current < 0x80) {
        i++;
      } else {
        final length = utf8SequenceLength(_input, i, end);
        if (length < 0) {
          _fail(WireReason.underRead);
          return false;
        }
        if (length == 0) {
          _fail(WireReason.invalidUtf8);
          return false;
        }
        i += length;
      }
    }
    _textStart = start;
    _textEnd = i;
    _textEscaped = escaped;
    _position = i + 1;
    return true;
  }

  /// Judges the escape that starts at [index] against OT-WIRE-022 and returns its length, or 0
  /// after a refusal. The canonical escapes are `\"`, `\\`, `\b`, `\t`, `\n`, `\f`, `\r` and
  /// `\u00` with two lowercase hex digits for every other character below U+0020. In the [name] of
  /// an object member every well-formed escape is `escaped-name` (OT-WIRE-023).
  int _checkEscape(int index, {required bool name}) {
    if (index + 1 >= _input.length) {
      _fail(WireReason.underRead);
      return 0;
    }
    switch (_input[index + 1]) {
      case _quote || _backslash || 0x62 || 0x74 || 0x6e || 0x66 || 0x72:
        if (name) {
          _fail(WireReason.escapedName);
          return 0;
        }
        return 2;
      case 0x2f:
        _fail(name ? WireReason.escapedName : WireReason.nonCanonicalText);
        return 0;
      case 0x75:
        for (var k = 0; k < 4; k++) {
          if (index + 2 + k >= _input.length) {
            _fail(WireReason.underRead);
            return 0;
          }
          if (_hexValue(_input[index + 2 + k]) < 0) {
            _fail(WireReason.syntax);
            return 0;
          }
        }
        final third = _input[index + 4];
        final fourth = _input[index + 5];
        final value = (_hexValue(third) << 4) | _hexValue(fourth);
        final lowercase = fourth < 0x41 || fourth > 0x46;
        if (name ||
            _input[index + 2] != 0x30 ||
            _input[index + 3] != 0x30 ||
            third > 0x31 ||
            !lowercase ||
            value == 0x08 ||
            value == 0x09 ||
            value == 0x0a ||
            value == 0x0c ||
            value == 0x0d) {
          _fail(name ? WireReason.escapedName : WireReason.nonCanonicalText);
          return 0;
        }
        return 6;
      default:
        _fail(WireReason.syntax);
        return 0;
    }
  }

  /// Moves to the name of the next entry of the object that is open and scans it: past the comma,
  /// unless the object has just opened, then the string token, which holds no escape. A byte that is
  /// no string is `syntax`: the text is not JSON.
  bool _scanEntryName() {
    if (_input[_position - 1] != _openBrace) {
      if (_input[_position] != _comma) {
        _fail(WireReason.syntax);
        return false;
      }
      _position++;
    }
    if (_position >= _input.length) {
      _fail(WireReason.underRead);
      return false;
    }
    if (_input[_position] != _quote) {
      _fail(WireReason.syntax);
      return false;
    }
    return _scanString(name: true);
  }

  /// Whether the string token scanned last is [name], an ASCII name, byte for byte.
  bool _textIs(String name) {
    if (_textEnd - _textStart != name.length) {
      return false;
    }
    for (var i = 0; i < name.length; i++) {
      if (_input[_textStart + i] != name.codeUnitAt(i)) {
        return false;
      }
    }
    return true;
  }

  void _requireOpen() {
    if (_depth == 0) {
      throw StateError('No object is open.');
    }
  }

  static int _hexValue(int digit) {
    if (digit >= 0x30 && digit <= 0x39) {
      return digit - 0x30;
    }
    if (digit >= 0x61 && digit <= 0x66) {
      return digit - 0x61 + 10;
    }
    return digit >= 0x41 && digit <= 0x46 ? digit - 0x41 + 10 : -1;
  }

  /// The string of the token [_scanString] has just scanned, escapes decoded.
  String _decodeScanned() {
    if (!_textEscaped) {
      return decodeUtf8(_input, _textStart, _textEnd);
    }
    // Every character of the token becomes at most one UTF-16 unit per byte, and an escape shrinks.
    final unescaped = Uint8List(_textEnd - _textStart);
    var length = 0;
    var i = _textStart;
    while (i < _textEnd) {
      final current = _input[i];
      if (current != _backslash) {
        unescaped[length++] = current;
        i++;
        continue;
      }
      final code = _input[i + 1];
      switch (code) {
        case 0x62:
          unescaped[length++] = 0x08;
        case 0x74:
          unescaped[length++] = 0x09;
        case 0x6e:
          unescaped[length++] = 0x0a;
        case 0x66:
          unescaped[length++] = 0x0c;
        case 0x72:
          unescaped[length++] = 0x0d;
        case 0x75:
          unescaped[length++] =
              (_hexValue(_input[i + 4]) << 4) | _hexValue(_input[i + 5]);
        default:
          // `\"` and `\\` stand for the character after the backslash.
          unescaped[length++] = code;
      }
      i += code == 0x75 ? 6 : 2;
    }
    return decodeUtf8(unescaped, 0, length);
  }
}
