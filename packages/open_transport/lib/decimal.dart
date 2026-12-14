// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The edge between `package:decimal` and the decimal128 slot (OpenTransport.Dart issues 33 and 77).
///
/// The decimal128 slot is a [Decimal128] everywhere a value meets the wire, in a generated DTO
/// too: it holds the datum, exponent included, and a reader returns that datum (OT-WIRE-303:
/// `1.50` and `1.5` are distinct data of one cohort). A [Decimal] holds a value only (its public
/// text, `scale` and `==` are those of the value), so it cannot be the slot type. These
/// conversions are for code that computes with `package:decimal`: they are exact, and they refuse
/// what no decimal128 datum can hold; nothing rounds. No reader or writer of the wire calls them.
///
/// For text a user typed, call [parseDecimalText]: it reads the text itself in time linear in its
/// length and refuses before any large integer is built. `Decimal.parse` then `toDecimal128` is the
/// slow path for untrusted values: `package:decimal` builds 10^scale for every view of a value with
/// fraction digits, so a short text such as `1e-1000000000` costs minutes there.
library;

import 'package:decimal/decimal.dart';

import 'open_transport.dart';

/// [Decimal128] to [Decimal].
extension Decimal128ToDecimal on Decimal128 {
  /// The exact value of this datum. The cohort is not kept: `1.50` and `1.5` give one [Decimal],
  /// and a zero of any exponent, a negative zero included, is [Decimal.zero]. Throws a
  /// [WireException] (`non-finite`) for NaN and the infinities, which have no value.
  Decimal toDecimal() {
    if (!isFinite) {
      throw const WireException(
        WireReason.nonFinite,
        'NaN and the infinities have no Decimal value',
      );
    }
    if (coefficient == BigInt.zero) {
      return Decimal.zero;
    }
    final sign = isNegative ? '-' : '';
    return Decimal.parse('$sign${coefficient}e$exponent');
  }
}

/// [Decimal] to [Decimal128].
extension DecimalToDecimal128 on Decimal {
  /// The decimal128 datum of this value: the datum of its plain text (`1.5` is coefficient 15,
  /// exponent -1; `1000` is coefficient 1000, exponent 0), and for an integer of more than 34
  /// digits the smallest exponent that holds it (`1e40` is coefficient 10^33, exponent 7).
  ///
  /// Throws a [WireException] (`range`, OT-WIRE-307) when no decimal128 datum has this value:
  /// more than 34 significant digits, or an exponent outside -6176 to 6111. Nothing is rounded.
  ///
  /// A large positive exponent is refused at once. A value with many fraction digits is not:
  /// reading its scale makes `package:decimal` build 10^scale, which grows at least quadratically
  /// (`1e-1000000` takes about a second, `1e-10000000` over a minute). For untrusted input, bound the
  /// exponent in the text before `Decimal.parse`, or use [parseDecimalText] instead.
  Decimal128 toDecimal128() {
    final sign = this.sign;
    if (sign == 0) {
      return Decimal128.fromDatum(
        negative: false,
        coefficient: BigInt.zero,
        exponent: 0,
      );
    }
    // A value that is a nonzero multiple of 10^6145 is at least 10^6145, above every decimal128
    // (OT-WIRE-307). `shift(-6145).isInteger` answers this before any large integer is built, so a
    // short text such as `1e1000000` is refused at once.
    if (shift(-6145).isInteger) {
      throw const WireException(
        WireReason.range,
        'no decimal128 holds a value of 10^6145 or more',
      );
    }
    final magnitude = sign < 0 ? -this : this;
    final scale = magnitude.scale;
    if (scale > 6176) {
      // `scale` is minimal, so its exponent -scale is below the smallest exponent, -6176.
      throw const WireException(
        WireReason.range,
        'no decimal128 holds that many fraction digits',
      );
    }
    // `scale` is the fewest fraction digits of the value, so the shift leaves an exact integer. The value
    // is not a multiple of 10^6145, so its last nonzero digit is below 10^6145, and it has at most 6176
    // fraction digits: the integer has no more digits than the value's own plus 6176, and no run of zeros
    // from a large exponent. A value at or above 10^6145 that passes here (`15e6144`) is refused by
    // `fromDatum`.
    var coefficient = magnitude.shift(scale).toBigInt();
    var exponent = -scale;
    final digits = coefficient.toString();
    final excess = digits.length - 34;
    if (excess > 0) {
      // Trailing zeros of an integer move into the exponent, in one step; any other excess is `range`.
      var zeros = 0;
      while (zeros < digits.length &&
          digits.codeUnitAt(digits.length - 1 - zeros) == _zero) {
        zeros++;
      }
      if (zeros >= excess) {
        coefficient = BigInt.parse(digits.substring(0, digits.length - excess));
        exponent += excess;
      }
    }
    return Decimal128.fromDatum(
      negative: sign < 0,
      coefficient: coefficient,
      exponent: exponent,
    );
  }
}

const int _zero = 0x30;

bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

/// The decimal128 datum of the decimal literal [text], the safe path for untrusted text: the same
/// datum as `Decimal.parse(text).toDecimal128()` (the datum of the value's plain text; `1.50` is
/// coefficient 15, exponent -1), computed in one pass over the code units of [text], time linear in
/// its length, with no regular expression, no `package:decimal` object and no large integer built
/// before the value is known to fit.
///
/// [text] is an optional sign, ASCII digits with an optional point, and an optional exponent
/// (`e` or `E`, an optional sign and digits); at least one digit. Anything else throws a
/// [WireException] (`syntax`). A value that no decimal128 holds throws a [WireException] (`range`,
/// OT-WIRE-307): more than 34 significant digits, or an exponent outside -6176 to 6111. Nothing is
/// rounded. This reads input text, not the wire: the wire's one decimal text is [Decimal128.parse].
Decimal128 parseDecimalText(String text) {
  const syntax = WireException(WireReason.syntax, 'not a decimal literal');
  const range = WireException(
    WireReason.range,
    'no decimal128 holds that value',
  );
  final n = text.length;
  var i = 0;
  var negative = false;
  if (i < n && (text.codeUnitAt(i) == 0x2b || text.codeUnitAt(i) == 0x2d)) {
    negative = text.codeUnitAt(i) == 0x2d;
    i++;
  }
  final wholeStart = i;
  while (i < n && _isDigit(text.codeUnitAt(i))) {
    i++;
  }
  final wholeEnd = i;
  var fractionStart = i;
  var fractionEnd = i;
  if (i < n && text.codeUnitAt(i) == 0x2e) {
    i++;
    fractionStart = i;
    while (i < n && _isDigit(text.codeUnitAt(i))) {
      i++;
    }
    fractionEnd = i;
  }
  final wholeLength = wholeEnd - wholeStart;
  final fractionLength = fractionEnd - fractionStart;
  if (wholeLength + fractionLength == 0) {
    throw syntax;
  }
  var exponentNegative = false;
  var exponentStart = i;
  var exponentEnd = i;
  if (i < n && (text.codeUnitAt(i) == 0x65 || text.codeUnitAt(i) == 0x45)) {
    i++;
    if (i < n && (text.codeUnitAt(i) == 0x2b || text.codeUnitAt(i) == 0x2d)) {
      exponentNegative = text.codeUnitAt(i) == 0x2d;
      i++;
    }
    exponentStart = i;
    while (i < n && _isDigit(text.codeUnitAt(i))) {
      i++;
    }
    exponentEnd = i;
    if (exponentEnd == exponentStart) {
      throw syntax;
    }
  }
  if (i != n) {
    throw syntax;
  }
  // The digits are the whole part then the fraction, numbered 0 to count - 1.
  final count = wholeLength + fractionLength;
  int unitAt(int k) => text.codeUnitAt(
    k < wholeLength ? wholeStart + k : fractionStart + k - wholeLength,
  );
  var first = 0;
  while (first < count && unitAt(first) == _zero) {
    first++;
  }
  if (first == count) {
    return Decimal128.fromDatum(
      negative: false,
      coefficient: BigInt.zero,
      exponent: 0,
    );
  }
  var last = count - 1;
  while (unitAt(last) == _zero) {
    last--;
  }
  if (last - first + 1 > 34) {
    throw range;
  }
  // An exponent of more than 15 significant digits puts a nonzero value outside every decimal128.
  var exponentFirst = exponentStart;
  while (exponentFirst < exponentEnd - 1 &&
      text.codeUnitAt(exponentFirst) == _zero) {
    exponentFirst++;
  }
  if (exponentEnd - exponentFirst > 15) {
    throw range;
  }
  final exponentValue = exponentEnd == exponentStart
      ? 0
      : int.parse(text.substring(exponentFirst, exponentEnd));
  final significant = StringBuffer();
  for (var k = first; k <= last; k++) {
    significant.writeCharCode(unitAt(k));
  }
  // The value is significant x 10^power.
  final power =
      (exponentNegative ? -exponentValue : exponentValue) -
      fractionLength +
      (count - 1 - last);
  final digits = last - first + 1;
  if (power < 0) {
    // The plain text has -power fraction digits: the datum is (significant, power).
    if (power < -6176) {
      throw range;
    }
    return Decimal128.fromDatum(
      negative: negative,
      coefficient: BigInt.parse(significant.toString()),
      exponent: power,
    );
  }
  // An integer of digits + power digits: exponent 0 when it has at most 34 digits, else the smallest
  // exponent that holds it.
  final length = digits + power;
  final exponent = length > 34 ? length - 34 : 0;
  if (exponent > 6111) {
    throw range;
  }
  return Decimal128.fromDatum(
    negative: negative,
    coefficient:
        BigInt.parse(significant.toString()) *
        BigInt.from(10).pow(power - exponent),
    exponent: exponent,
  );
}
