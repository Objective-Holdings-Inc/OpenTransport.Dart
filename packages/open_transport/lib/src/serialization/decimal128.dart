// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'bits.dart';
import 'decimal32.dart';
import 'decimal64.dart';
import 'decimal_format.dart';
import 'decimal_text.dart';
import 'decimal_value.dart';
import 'exact_integers.dart';
import 'int128.dart';
import 'json_number_reader.dart';
import 'rounding_mode.dart';
import 'uint128.dart';
import 'uint64.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

const DecimalFormat _format = DecimalFormat.decimal128;

/// An IEEE 754-2008 decimal128 value in the BID encoding: the `decimal128` slot kind, the general
/// decimal of OpenTransport (money included).
///
/// Held as the two 64-bit patterns of the 128 bits, [hi] first. A datum is a sign, a coefficient of
/// at most 34 digits and an exponent from -6176 to 6111; data of equal value and different
/// exponents (`1.50` and `1.5`, one cohort) are distinct data and both survive every read and
/// write. `==`, [hashCode] and [compareTo] are by value, as in C#: `1.50 == 1.5`, and a negative
/// zero equals zero. [sameDatum] is the identity of the bits, which is what a round trip must keep.
/// The wrapper can hold NaN, infinities and other patterns that are no datum (the wire refuses
/// them); such a pattern equals only the very same bits, and [compareTo] throws for it.
///
/// The arithmetic is exact: an operation returns the exact result, rounds once with the mode it is
/// given, or throws a [WireException] that names why it cannot: `range` when the result needs more
/// than 34 digits at every exponent or does not fit the target, `non-finite` when it is above the
/// largest value or divides by zero. Nothing here goes through a binary float, and a result that is
/// zero is positive zero.
final class Decimal128 implements Comparable<Decimal128> {
  /// The value with these 64-bit patterns of the 128 BID bits, [hi] first. Any pattern is held;
  /// the wire refuses the ones that are no datum.
  Decimal128.fromBits(this.hi, this.lo) {
    ensureExactIntegers();
  }

  /// The value of the datum; throws a [WireException] (`range`) when the format has no such datum.
  /// A negative zero is a datum here; the writers fold it.
  factory Decimal128.fromDatum({
    required bool negative,
    required BigInt coefficient,
    required int exponent,
  }) {
    if (!_format.contains(coefficient, exponent)) {
      throw WireException(
        WireReason.range,
        'no decimal128 holds the coefficient $coefficient and the exponent $exponent',
      );
    }
    final bits = _format.compose(negative, coefficient, exponent);
    return Decimal128.fromBits(highBits(bits), lowBits(bits));
  }

  /// The integer [value] with exponent 0; throws a [WireException] (`range`) when it has more
  /// than 34 digits.
  factory Decimal128.fromBigInt(BigInt value) => Decimal128.fromDatum(
    negative: value.isNegative,
    coefficient: value.abs(),
    exponent: 0,
  );

  /// The integer [value] with exponent 0.
  factory Decimal128.fromInt(int value) =>
      Decimal128.fromBigInt(BigInt.from(value));

  /// The integer [value] with exponent 0, which always fits.
  factory Decimal128.fromUint64(Uint64 value) =>
      Decimal128.fromBigInt(value.toBigInt());

  /// The integer [value] with exponent 0; throws a [WireException] (`range`) when it has more
  /// than 34 digits.
  factory Decimal128.fromInt128(Int128 value) =>
      Decimal128.fromBigInt(value.toBigInt());

  /// The integer [value] with exponent 0; throws a [WireException] (`range`) when it has more
  /// than 34 digits.
  factory Decimal128.fromUint128(Uint128 value) =>
      Decimal128.fromBigInt(value.toBigInt());

  /// Reads the canonical JSON text of a decimal128 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Decimal128.parse(String text) {
    final reader = JsonNumberReader();
    final value = reader.parseDecimal128(utf8.encode(text));
    if (value == null) {
      throw WireException(
        reader.reason,
        'not a canonical decimal128 text: $text',
      );
    }
    return value;
  }

  /// The value zero with exponent 0 (`0E+0`), which is not the all-zero bit pattern (`0E-6176`).
  static final Decimal128 zero = Decimal128.fromDatum(
    negative: false,
    coefficient: BigInt.zero,
    exponent: 0,
  );

  /// The high 64 bits, as an `int` pattern.
  final int hi;

  /// The low 64 bits, as an `int` pattern.
  final int lo;

  /// The 128 bits as an unsigned [BigInt].
  BigInt get bits => unsigned128(hi, lo);

  /// Whether the value is neither NaN nor an infinity.
  bool get isFinite => ((hi >>> 58) & 0x1f) < 30;

  /// The sign of the datum, set for a negative zero too. Throws a [WireException] when the bits
  /// hold no datum.
  bool get isNegative => _datum.negative;

  /// The coefficient of the datum. Throws a [WireException] when the bits hold no datum.
  BigInt get coefficient => _datum.coefficient;

  /// The exponent of the datum. Throws a [WireException] when the bits hold no datum.
  int get exponent => _datum.exponent;

  ({bool negative, BigInt coefficient, int exponent}) get _datum =>
      _format.datumOf(bits);

  /// The same datum as a decimal64; throws a [WireException] (`range`) when it has more than 16
  /// digits or an exponent outside -398 to 369.
  Decimal64 toDecimal64() {
    final datum = _datum;
    return Decimal64.fromDatum(
      negative: datum.negative,
      coefficient: datum.coefficient,
      exponent: datum.exponent,
    );
  }

  /// The same datum as a decimal32; throws a [WireException] (`range`) when it has more than 7
  /// digits or an exponent outside -101 to 90.
  Decimal32 toDecimal32() {
    final datum = _datum;
    return Decimal32.fromDatum(
      negative: datum.negative,
      coefficient: datum.coefficient,
      exponent: datum.exponent,
    );
  }

  /// The value as an integer; throws a [WireException] (`range`) unless the value is a whole number.
  BigInt toBigInt() {
    final datum = _datum;
    final signed = _signed(datum);
    if (datum.exponent >= 0) {
      return signed * _pow10(datum.exponent);
    }
    final divisor = _pow10(-datum.exponent);
    if (signed.remainder(divisor) != BigInt.zero) {
      throw WireException(WireReason.range, '$this is not a whole number');
    }
    return signed ~/ divisor;
  }

  /// Adds exactly; the result has the smaller of the two exponents (the IEEE preferred exponent).
  /// Throws a [WireException]: `range` when the exact sum needs more than 34 digits, `non-finite`
  /// when it is above the largest value.
  Decimal128 addExact(Decimal128 other) {
    final a = _datum;
    final b = other._datum;
    final exponent = a.exponent < b.exponent ? a.exponent : b.exponent;
    return _store(
      _signed(a) * _pow10(a.exponent - exponent) +
          _signed(b) * _pow10(b.exponent - exponent),
      exponent,
    );
  }

  /// Subtracts exactly; the result has the smaller of the two exponents. Throws a [WireException]:
  /// `range` when the exact difference needs more than 34 digits, `non-finite` when it is above the
  /// largest value.
  Decimal128 subtractExact(Decimal128 other) {
    final a = _datum;
    final b = other._datum;
    final exponent = a.exponent < b.exponent ? a.exponent : b.exponent;
    return _store(
      _signed(a) * _pow10(a.exponent - exponent) -
          _signed(b) * _pow10(b.exponent - exponent),
      exponent,
    );
  }

  /// Multiplies exactly; the result has the sum of the two exponents. Throws a [WireException]:
  /// `range` when the exact product needs more than 34 digits or an exponent below -6176,
  /// `non-finite` when it is above the largest value.
  Decimal128 multiplyExact(Decimal128 other) {
    final a = _datum;
    final b = other._datum;
    return _store(_signed(a) * _signed(b), a.exponent + b.exponent);
  }

  /// Divides and rounds the exact quotient once, to the exponent of [quantum], with [mode].
  /// Throws a [WireException]: `non-finite` when the divisor is zero, `range` when the rounded
  /// coefficient needs more than 34 digits.
  Decimal128 divide(
    Decimal128 divisor,
    Decimal128 quantum,
    DecimalRounding mode,
  ) {
    final a = _datum;
    final b = divisor._datum;
    final q = quantum._datum;
    if (b.coefficient == BigInt.zero) {
      throw const WireException(WireReason.nonFinite, 'division by zero');
    }
    // a / b in units of 10^q.exponent is (signed(a) * 10^shift) / signed(b) when shift is not negative.
    final shift = a.exponent - b.exponent - q.exponent;
    final numerator = _signed(a) * (shift >= 0 ? _pow10(shift) : BigInt.one);
    final denominator = _signed(b) * (shift < 0 ? _pow10(-shift) : BigInt.one);
    return _finish(_roundQuotient(numerator, denominator, mode), q.exponent);
  }

  /// Gives the value the exponent of [quantum]: it rounds once with [mode] when that drops digits
  /// and extends with zeros when it adds them. Throws a [WireException] (`range`) when the
  /// coefficient at that exponent needs more than 34 digits.
  Decimal128 quantize(Decimal128 quantum, DecimalRounding mode) =>
      _quantizeDatum(_datum, quantum._datum.exponent, mode);

  /// Keeps at most [digits] fraction digits, rounding once with [mode]; a value with fewer is
  /// returned as it is and never extended. [digits] may be negative (tens, hundreds, ...). Throws a
  /// [WireException] (`range`) when the rounded coefficient needs more than 34 digits or the
  /// exponent leaves the kind.
  Decimal128 round(int digits, DecimalRounding mode) {
    final datum = _datum;
    if (datum.exponent >= -digits) {
      return this;
    }
    return _quantizeDatum(datum, -digits, mode);
  }

  /// Compares by value, not by datum: `1.50` and `1.5` compare equal. Throws a [WireException]
  /// when either value holds no datum.
  @override
  int compareTo(Decimal128 other) {
    final a = _datum;
    final b = other._datum;
    final exponent = a.exponent < b.exponent ? a.exponent : b.exponent;
    final left = _signed(a) * _pow10(a.exponent - exponent);
    final right = _signed(b) * _pow10(b.exponent - exponent);
    return left.compareTo(right).sign;
  }

  /// Whether [other] is the very same datum, the bits included: `1.50` is not the same datum as
  /// `1.5`, and a negative zero is not the same datum as zero, though they are equal by `==`.
  bool sameDatum(Decimal128 other) => other.hi == hi && other.lo == lo;

  /// Equal by value (see [compareTo]); a pattern that holds no datum equals only the same bits.
  @override
  bool operator ==(Object other) =>
      other is Decimal128 && decimalValueEquals(_format, bits, other.bits);

  @override
  int get hashCode => decimalValueHash(_format, bits);

  /// The canonical JSON text (a negative zero is written as zero), or `NaN`, `Infinity`,
  /// `-Infinity` or `invalid(0x...)` for a pattern the wire refuses.
  @override
  String toString() {
    final decoded = _format.decode(bits);
    switch (decoded.reason) {
      case WireReason.none:
      case WireReason.negativeZero:
        return decimalText(
          decoded.negative && decoded.reason == WireReason.none,
          decoded.coefficient.toString(),
          decoded.exponent,
        );
      case WireReason.nonFinite:
        return (hi >>> 58) & 1 != 0
            ? 'NaN'
            : (decoded.negative ? '-Infinity' : 'Infinity');
      default:
        return 'invalid(0x${bits.toRadixString(16)})';
    }
  }
}

BigInt _signed(({bool negative, BigInt coefficient, int exponent}) datum) =>
    datum.negative ? -datum.coefficient : datum.coefficient;

BigInt _pow10(int power) => BigInt.from(10).pow(power);

Decimal128 _quantizeDatum(
  ({bool negative, BigInt coefficient, int exponent}) datum,
  int exponent,
  DecimalRounding mode,
) {
  final shift = datum.exponent - exponent;
  final rounded = shift >= 0
      ? _signed(datum) * _pow10(shift)
      : _roundQuotient(_signed(datum), _pow10(-shift), mode);
  return _finish(rounded, exponent);
}

/// A rounded coefficient at a fixed exponent: it must fit 34 digits, and zero is positive.
Decimal128 _finish(BigInt signed, int exponent) {
  final magnitude = signed.abs();
  if (magnitude >= _format.limit ||
      exponent < _format.minExponent ||
      exponent > _format.maxExponent) {
    throw WireException(
      WireReason.range,
      'the coefficient $magnitude at the exponent $exponent does not fit a decimal128',
    );
  }
  return Decimal128.fromDatum(
    negative: signed.isNegative,
    coefficient: magnitude,
    exponent: exponent,
  );
}

/// The value `signed * 10^exponent` as a datum, with the preferred exponent when it fits and
/// otherwise the nearest exponent at which the exact value fits (IEEE clamping): digits are dropped
/// only when they are zeros, and zeros are added only to bring a too large exponent into range. A
/// value that cannot be held exactly is refused.
Decimal128 _store(BigInt signed, int exponentIn) {
  var exponent = exponentIn;
  final negative = signed.isNegative;
  var coefficient = signed.abs();
  if (coefficient == BigInt.zero) {
    return Decimal128.fromDatum(
      negative: false,
      coefficient: BigInt.zero,
      exponent: exponent.clamp(_format.minExponent, _format.maxExponent),
    );
  }
  final digits = coefficient.toString().length;
  if (exponent + digits - 1 > _format.maxExponent + _format.digits - 1) {
    throw const WireException(
      WireReason.nonFinite,
      'the result is above the largest decimal128',
    );
  }
  if (digits > _format.digits) {
    final drop = digits - _format.digits;
    coefficient = _dropZeros(coefficient, drop);
    exponent += drop;
  }
  if (exponent < _format.minExponent) {
    coefficient = _dropZeros(coefficient, _format.minExponent - exponent);
    exponent = _format.minExponent;
  }
  if (exponent > _format.maxExponent) {
    coefficient *= _pow10(exponent - _format.maxExponent);
    exponent = _format.maxExponent;
    if (coefficient >= _format.limit) {
      throw const WireException(
        WireReason.nonFinite,
        'the result is above the largest decimal128',
      );
    }
  }
  return Decimal128.fromDatum(
    negative: negative,
    coefficient: coefficient,
    exponent: exponent,
  );
}

/// Divides the coefficient by 10^count when that is exact, otherwise refuses with `range`.
BigInt _dropZeros(BigInt coefficient, int count) {
  final divisor = _pow10(count);
  if (coefficient.remainder(divisor) != BigInt.zero) {
    throw WireException(
      WireReason.range,
      'the exact result needs more than ${_format.digits} digits or an exponent below ${_format.minExponent}',
    );
  }
  return coefficient ~/ divisor;
}

/// The integer nearest to `numerator / denominator` by [mode]; the denominator is not zero.
BigInt _roundQuotient(
  BigInt numeratorIn,
  BigInt denominatorIn,
  DecimalRounding mode,
) {
  final flip = denominatorIn.isNegative;
  final numerator = flip ? -numeratorIn : numeratorIn;
  final denominator = flip ? -denominatorIn : denominatorIn;
  final quotient = numerator ~/ denominator;
  final remainder = numerator.remainder(denominator);
  if (remainder == BigInt.zero) {
    return quotient;
  }
  final negative = numerator.isNegative;
  final step = negative ? -BigInt.one : BigInt.one;
  final half = (remainder.abs() * BigInt.two).compareTo(denominator);
  switch (mode) {
    case DecimalRounding.toZero:
      return quotient;
    case DecimalRounding.toPositiveInfinity:
      return negative ? quotient : quotient + BigInt.one;
    case DecimalRounding.toNegativeInfinity:
      return negative ? quotient - BigInt.one : quotient;
    case DecimalRounding.awayFromZero:
      return half >= 0 ? quotient + step : quotient;
    case DecimalRounding.toEven:
      return half > 0 || (half == 0 && quotient.isOdd)
          ? quotient + step
          : quotient;
  }
}
