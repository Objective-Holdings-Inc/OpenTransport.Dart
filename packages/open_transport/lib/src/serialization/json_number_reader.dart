// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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

const int _zero = 0x30; // '0'
const int _nine = 0x39; // '9'
const int _minus = 0x2d; // '-'
const int _plus = 0x2b; // '+'
const int _point = 0x2e; // '.'
const int _lowerE = 0x65; // 'e'
const int _upperE = 0x45; // 'E'

/// The longest canonical JSON text of an int8, in bytes.
const int _int8Length = 4;
const int _int16Length = 6;
const int _int32Length = 11;
const int _int64Length = 20;
const int _int128Length = 40;
const int _uint8Length = 3;
const int _uint16Length = 5;
const int _uint32Length = 10;
const int _uint64Length = 20;
const int _uint128Length = 39;
const int _binary16Length = 11;
const int _binary32Length = 22;
const int _binary64Length = 25;
const int _binary128Length = 44;

/// A strict reader of the canonical JSON text of every numeric kind (`spec/number-text.md`).
///
/// Each `parse` method takes the exact bytes of one JSON value and either returns the value or
/// returns null and sets [reason] to the one reason the text is refused. The reader decides from
/// the bytes of the token (OT-WIRE-025): integers and decimals are never read through a `double`,
/// a float is rounded exactly with big integers, and a text is accepted only when the writer would
/// write exactly that text for the value it denotes. Whitespace is never skipped (design lock
/// D16): a space anywhere in the value is `syntax`, and so is a byte after the number.
///
/// One reader can parse any number of values; [reason] describes the last one.
final class JsonNumberReader {
  /// Creates a reader.
  ///
  /// Throws an [UnsupportedError] on a platform without an exact 64-bit `int` (dart2js).
  JsonNumberReader() {
    ensureExactIntegers();
  }

  WireReason _reason = WireReason.none;
  Uint8List _json = Uint8List(0);

  // The last scanned token: its sign and the byte ranges of its parts.
  bool _negative = false;
  int _integerStart = 0;
  int _integerEnd = 0;
  int _fractionStart = 0;
  int _fractionEnd = 0;
  bool _hasExponent = false;
  int _exponentMarker = 0;
  int _exponentSign = 0;
  int _exponentStart = 0;
  int _exponentEnd = 0;

  /// The reason the last `parse` refused its text, or [WireReason.none] when it returned a value.
  WireReason get reason => _reason;

  /// Reads an int8.
  int? parseInt8(Uint8List json) =>
      _parseSignedNarrow(json, _int8Length, 127, 128);

  /// Reads an int16.
  int? parseInt16(Uint8List json) =>
      _parseSignedNarrow(json, _int16Length, 32767, 32768);

  /// Reads an int32.
  int? parseInt32(Uint8List json) =>
      _parseSignedNarrow(json, _int32Length, 2147483647, 2147483648);

  /// Reads an int64, which is also how a duration in microseconds is read.
  int? parseInt64(Uint8List json) {
    if (!_scanInteger(json, _int64Length)) {
      return null;
    }
    if (_integerLength <= 18) {
      final magnitude = _smallMagnitude();
      return _negative ? -magnitude : magnitude;
    }
    final magnitude = _bigMagnitude();
    if (_negative
        ? magnitude > (BigInt.one << 63)
        : magnitude > (BigInt.one << 63) - BigInt.one) {
      return _refuse(WireReason.range);
    }
    return lowBits(_negative ? -magnitude : magnitude);
  }

  /// Reads a duration: an int64 count of microseconds.
  Duration? parseDuration(Uint8List json) {
    final microseconds = parseInt64(json);
    return microseconds == null ? null : Duration(microseconds: microseconds);
  }

  /// Reads a uint8.
  int? parseUint8(Uint8List json) =>
      _parseUnsignedNarrow(json, _uint8Length, 0xff);

  /// Reads a uint16.
  int? parseUint16(Uint8List json) =>
      _parseUnsignedNarrow(json, _uint16Length, 0xffff);

  /// Reads a uint32.
  int? parseUint32(Uint8List json) =>
      _parseUnsignedNarrow(json, _uint32Length, 0xffffffff);

  /// Reads a uint64.
  Uint64? parseUint64(Uint8List json) {
    if (!_scanInteger(json, _uint64Length)) {
      return null;
    }
    if (_negative) {
      return _refuse(WireReason.range);
    }
    if (_integerLength <= 18) {
      return Uint64.fromBits(_smallMagnitude());
    }
    final magnitude = _bigMagnitude();
    return magnitude > mask64
        ? _refuse(WireReason.range)
        : Uint64.fromBits(lowBits(magnitude));
  }

  /// Reads an int128.
  Int128? parseInt128(Uint8List json) {
    if (!_scanInteger(json, _int128Length)) {
      return null;
    }
    final magnitude = _bigMagnitude();
    if (_negative
        ? magnitude > (BigInt.one << 127)
        : magnitude > (BigInt.one << 127) - BigInt.one) {
      return _refuse(WireReason.range);
    }
    final value = _negative ? -magnitude : magnitude;
    return Int128.fromParts(highBits(value), lowBits(value));
  }

  /// Reads a uint128.
  Uint128? parseUint128(Uint8List json) {
    if (!_scanInteger(json, _uint128Length)) {
      return null;
    }
    if (_negative) {
      return _refuse(WireReason.range);
    }
    final magnitude = _bigMagnitude();
    return magnitude >= (BigInt.one << 128)
        ? _refuse(WireReason.range)
        : Uint128.fromParts(highBits(magnitude), lowBits(magnitude));
  }

  /// Reads a binary16; the canonical text is the shortest digits of the width, in the ECMAScript layout.
  Float16? parseBinary16(Uint8List json) {
    final bits = _parseFloatBits(json, _binary16Length, BinaryFormat.binary16);
    return bits == null ? null : Float16.fromBits(bits.toInt());
  }

  /// Reads a binary32; the canonical text is the shortest digits of the width, in the ECMAScript layout.
  Float32? parseBinary32(Uint8List json) {
    final bits = _parseFloatBits(json, _binary32Length, BinaryFormat.binary32);
    return bits == null ? null : Float32.fromBits(bits.toInt());
  }

  /// Reads a binary64; the canonical text is the shortest digits of the width, in the ECMAScript layout.
  double? parseBinary64(Uint8List json) {
    final bits = _parseFloatBits(json, _binary64Length, BinaryFormat.binary64);
    return bits == null ? null : bitsToDouble(lowBits(bits));
  }

  /// Reads a binary128; the canonical text is the shortest digits of the width, in the ECMAScript layout.
  Float128? parseBinary128(Uint8List json) {
    final bits = _parseFloatBits(
      json,
      _binary128Length,
      BinaryFormat.binary128,
    );
    return bits == null
        ? null
        : Float128.fromParts(highBits(bits), lowBits(bits));
  }

  /// Reads a decimal32 in its to-scientific-string text; a negative zero is refused.
  Decimal32? parseDecimal32(Uint8List json) {
    if (!_parseDecimal(json, DecimalFormat.decimal32)) {
      return null;
    }
    final coefficient = _decimalCoefficient;
    final exponent = _decimalExponent;
    final sign = _negative ? 1 << 31 : 0;
    final biased = exponent + 101;
    final bits = coefficient < (1 << 23)
        ? sign | (biased << 23) | coefficient
        : sign | (3 << 29) | (biased << 21) | (coefficient - (1 << 23));
    return Decimal32.fromBits(bits);
  }

  /// Reads a decimal64 in its to-scientific-string text; a negative zero is refused.
  Decimal64? parseDecimal64(Uint8List json) {
    if (!_parseDecimal(json, DecimalFormat.decimal64)) {
      return null;
    }
    final coefficient = _decimalCoefficient;
    final exponent = _decimalExponent;
    final sign = _negative ? minInt64 : 0;
    final biased = exponent + 398;
    final bits = coefficient < (1 << 53)
        ? sign | (biased << 53) | coefficient
        : sign | (3 << 61) | (biased << 51) | (coefficient - (1 << 53));
    return Decimal64.fromBits(bits);
  }

  /// Reads a decimal128 in its to-scientific-string text; a negative zero is refused.
  Decimal128? parseDecimal128(Uint8List json) {
    if (!_parseDecimal(json, DecimalFormat.decimal128)) {
      return null;
    }
    if (_decimalDigits.length <= 18) {
      // A coefficient below 10^18 fits an int, and below 2^113 the small form holds it.
      final hi = (_negative ? minInt64 : 0) | ((_decimalExponent + 6176) << 49);
      return Decimal128.fromBits(hi, _decimalCoefficient);
    }
    final bits = DecimalFormat.decimal128.compose(
      _negative,
      BigInt.parse(_decimalDigits),
      _decimalExponent,
    );
    return Decimal128.fromBits(highBits(bits), lowBits(bits));
  }

  // ----- token scan -----

  /// Records the refusal and returns null, so a parse can `return _refuse(...)`.
  Null _refuse(WireReason reason) {
    _reason = reason;
    return null;
  }

  bool _refuseBool(WireReason reason) {
    _reason = reason;
    return false;
  }

  bool _isWord(String word) {
    if (_json.length != word.length) {
      return false;
    }
    for (var i = 0; i < word.length; i++) {
      if (_json[i] != word.codeUnitAt(i)) {
        return false;
      }
    }
    return true;
  }

  bool _isDigit(int index) =>
      index < _json.length && _json[index] >= _zero && _json[index] <= _nine;

  /// Classifies the bytes of one JSON value as a number token and records its parts. The refusals
  /// are, in order: nothing to read (`under-read`); a string, array or object (`wrong-type`);
  /// `true` and `false` (`wrong-type`); `null` (`null-not-allowed`); any other bytes that do not
  /// form one RFC 8259 number, whitespace included (`syntax`); and a token longer than [maxLength]
  /// (`too-long`).
  bool _scan(Uint8List json, int maxLength) {
    _reason = WireReason.none;
    _json = json;
    if (json.isEmpty) {
      return _refuseBool(WireReason.underRead);
    }
    final first = json[0];
    if (first == 0x22 || first == 0x5b || first == 0x7b) {
      return _refuseBool(WireReason.wrongType);
    }
    if (first == 0x74) {
      return _refuseBool(
        _isWord('true') ? WireReason.wrongType : WireReason.syntax,
      );
    }
    if (first == 0x66) {
      return _refuseBool(
        _isWord('false') ? WireReason.wrongType : WireReason.syntax,
      );
    }
    if (first == 0x6e) {
      return _refuseBool(
        _isWord('null') ? WireReason.nullNotAllowed : WireReason.syntax,
      );
    }

    var i = 0;
    _negative = false;
    if (json[i] == _minus) {
      _negative = true;
      i++;
    }
    _integerStart = i;
    if (i < json.length && json[i] == _zero) {
      i++;
    } else if (i < json.length && json[i] > _zero && json[i] <= _nine) {
      while (_isDigit(i)) {
        i++;
      }
    } else {
      return _refuseBool(WireReason.syntax);
    }
    _integerEnd = i;

    _fractionStart = i;
    _fractionEnd = i;
    if (i < json.length && json[i] == _point) {
      i++;
      _fractionStart = i;
      while (_isDigit(i)) {
        i++;
      }
      if (i == _fractionStart) {
        return _refuseBool(WireReason.syntax);
      }
      _fractionEnd = i;
    }

    _hasExponent = false;
    _exponentMarker = 0;
    _exponentSign = 0;
    _exponentStart = i;
    _exponentEnd = i;
    if (i < json.length && (json[i] == _lowerE || json[i] == _upperE)) {
      _hasExponent = true;
      _exponentMarker = json[i++];
      if (i < json.length && (json[i] == _plus || json[i] == _minus)) {
        _exponentSign = json[i++];
      }
      _exponentStart = i;
      while (_isDigit(i)) {
        i++;
      }
      if (i == _exponentStart) {
        return _refuseBool(WireReason.syntax);
      }
      _exponentEnd = i;
    }

    if (i != json.length) {
      return _refuseBool(WireReason.syntax);
    }
    if (json.length > maxLength) {
      return _refuseBool(WireReason.tooLong);
    }
    return true;
  }

  int get _integerLength => _integerEnd - _integerStart;

  bool get _integerIsZero =>
      _integerLength == 1 && _json[_integerStart] == _zero;

  bool get _hasFraction => _fractionEnd > _fractionStart;

  /// The exponent digits as a number, saturating far beyond any kind's range.
  int get _exponentValue {
    var value = 0;
    for (var i = _exponentStart; i < _exponentEnd; i++) {
      value = value * 10 + (_json[i] - _zero);
      if (value > 1000000) {
        value = 1000000;
      }
    }
    return _exponentSign == _minus ? -value : value;
  }

  /// The integer digits of a token of at most 18 digits.
  int _smallMagnitude() {
    var value = 0;
    for (var i = _integerStart; i < _integerEnd; i++) {
      value = value * 10 + (_json[i] - _zero);
    }
    return value;
  }

  BigInt _bigMagnitude() =>
      BigInt.parse(String.fromCharCodes(_json, _integerStart, _integerEnd));

  // ----- integers -----

  /// Scans an integer token: the grammar of `int-text`, with a fraction, an exponent or a negative
  /// zero refused as `non-canonical-text`.
  bool _scanInteger(Uint8List json, int maxLength) {
    if (!_scan(json, maxLength)) {
      return false;
    }
    if (_hasFraction || _hasExponent || (_negative && _integerIsZero)) {
      return _refuseBool(WireReason.nonCanonicalText);
    }
    return true;
  }

  int? _parseSignedNarrow(
    Uint8List json,
    int maxLength,
    int maxPositive,
    int maxNegative,
  ) {
    if (!_scanInteger(json, maxLength)) {
      return null;
    }
    final magnitude = _smallMagnitude();
    if (_negative) {
      return magnitude > maxNegative ? _refuse(WireReason.range) : -magnitude;
    }
    return magnitude > maxPositive ? _refuse(WireReason.range) : magnitude;
  }

  int? _parseUnsignedNarrow(Uint8List json, int maxLength, int max) {
    if (!_scanInteger(json, maxLength)) {
      return null;
    }
    if (_negative) {
      return _refuse(WireReason.range);
    }
    final magnitude = _smallMagnitude();
    return magnitude > max ? _refuse(WireReason.range) : magnitude;
  }

  // ----- binary floats -----

  /// `float-text` of `number-text.md` section 3.3.
  bool get _isFloatText {
    if (_hasExponent) {
      return _integerLength == 1 &&
          !_integerIsZero &&
          (!_hasFraction || _json[_fractionEnd - 1] != _zero) &&
          _exponentMarker == _lowerE &&
          _exponentSign != 0 &&
          _exponentDigitsHaveNoLeadingZero;
    }
    if (!_hasFraction) {
      return _integerIsZero || _integerLength <= 21;
    }
    return (_integerIsZero || _integerLength <= 21) &&
        _json[_fractionEnd - 1] != _zero;
  }

  bool get _exponentDigitsHaveNoLeadingZero =>
      _exponentEnd - _exponentStart == 1 || _json[_exponentStart] != _zero;

  /// Reads a float token into the pattern of [format], or returns null with the reason.
  BigInt? _parseFloatBits(Uint8List json, int maxLength, BinaryFormat format) {
    if (!_scan(json, maxLength)) {
      return null;
    }
    if (!_isFloatText) {
      return _refuse(WireReason.nonCanonicalText);
    }
    final digits =
        String.fromCharCodes(_json, _integerStart, _integerEnd) +
        String.fromCharCodes(_json, _fractionStart, _fractionEnd);
    final exponent10 =
        (_hasExponent ? _exponentValue : 0) - (_fractionEnd - _fractionStart);
    var magnitude = _roundDigits(format, digits, exponent10);
    if (magnitude == null) {
      return _refuse(WireReason.range);
    }
    if (_negative) {
      magnitude |= BigInt.one << format.signShift;
    }
    final canonical = format.format(magnitude);
    if (!_equalsText(canonical)) {
      return _refuse(WireReason.nonCanonicalText);
    }
    return magnitude;
  }

  /// The pattern of the format nearest to `digits * 10^exponent10`, or null when it rounds to an
  /// infinity.
  static BigInt? _roundDigits(
    BinaryFormat format,
    String digits,
    int exponent10,
  ) {
    var start = 0;
    while (start < digits.length && digits.codeUnitAt(start) == _zero) {
      start++;
    }
    if (start == digits.length) {
      return BigInt.zero;
    }
    final significant = digits.substring(start);
    if (significant.length + exponent10 > 5000) {
      return null;
    }
    if (significant.length + exponent10 < -5000) {
      return BigInt.zero;
    }
    final coefficient = BigInt.parse(significant);
    final ten = BigInt.from(10);
    return exponent10 >= 0
        ? format.roundRational(coefficient * ten.pow(exponent10), BigInt.one)
        : format.roundRational(coefficient, ten.pow(-exponent10));
  }

  /// Whether the scanned bytes are exactly [text].
  bool _equalsText(String text) {
    if (_json.length != text.length) {
      return false;
    }
    for (var i = 0; i < text.length; i++) {
      if (_json[i] != text.codeUnitAt(i)) {
        return false;
      }
    }
    return true;
  }

  // ----- decimals -----

  String _decimalDigits = '';
  int _decimalExponent = 0;

  int get _decimalCoefficient =>
      _decimalDigits.isEmpty ? 0 : int.parse(_decimalDigits);

  /// `dec-text` of `number-text.md` section 4.2: plain, or one digit, an optional fraction, an
  /// upper-case `E`, a sign and exponent digits without a leading zero.
  bool get _isDecimalText =>
      !_hasExponent ||
      (_integerLength == 1 &&
          _exponentMarker == _upperE &&
          _exponentSign != 0 &&
          _exponentDigitsHaveNoLeadingZero);

  /// Reads a decimal token of [format]: the sign stays in [_negative], the coefficient digits (no
  /// leading zeros, empty for zero) in [_decimalDigits] and the exponent in [_decimalExponent].
  bool _parseDecimal(Uint8List json, DecimalFormat format) {
    if (!_scan(json, format.maxTextLength)) {
      return false;
    }
    if (!_isDecimalText) {
      return _refuseBool(WireReason.nonCanonicalText);
    }
    // The integer and fraction digits joined, without leading zeros; trailing zeros count, as the
    // datum keeps them.
    final all =
        String.fromCharCodes(_json, _integerStart, _integerEnd) +
        String.fromCharCodes(_json, _fractionStart, _fractionEnd);
    var start = 0;
    while (start < all.length && all.codeUnitAt(start) == _zero) {
      start++;
    }
    final digits = all.substring(start);
    final exponent =
        (_hasExponent ? _exponentValue : 0) - (_fractionEnd - _fractionStart);
    if (digits.length > format.digits ||
        exponent < format.minExponent ||
        exponent > format.maxExponent) {
      return _refuseBool(WireReason.range);
    }
    if (_negative && digits.isEmpty) {
      return _refuseBool(WireReason.negativeZero);
    }
    final canonical = decimalText(
      _negative,
      digits.isEmpty ? '0' : digits,
      exponent,
    );
    if (!_equalsText(canonical)) {
      return _refuseBool(WireReason.nonCanonicalText);
    }
    _decimalDigits = digits;
    _decimalExponent = exponent;
    return true;
  }
}
