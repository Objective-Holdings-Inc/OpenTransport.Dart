// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The shape of one IEEE 754 binary interchange format.
///
/// Every float operation of this package (text, rounding, exact narrowing and widening) is written
/// once, with exact big-integer arithmetic, for all four widths. The runtime's own formatter and
/// parser are never used: a vector that disagrees with them is a vector, not a bug here.
enum BinaryFormat {
  /// binary16: 11 bits of precision, 5 exponent bits.
  binary16(11, 5),

  /// binary32: 24 bits of precision, 8 exponent bits.
  binary32(24, 8),

  /// binary64: 53 bits of precision, 11 exponent bits.
  binary64(53, 11),

  /// binary128: 113 bits of precision, 15 exponent bits.
  binary128(113, 15);

  const BinaryFormat(this.precision, this.exponentBits);

  /// Precision in bits, the hidden bit included.
  final int precision;

  /// Width of the exponent field.
  final int exponentBits;

  /// The exponent bias.
  int get bias => (1 << (exponentBits - 1)) - 1;

  /// The exponent of the unit in the last place of the smallest normal and of every subnormal value.
  int get minUnitExponent => 1 - bias - (precision - 1);

  /// The largest biased exponent of a finite value.
  int get maxBiasedExponent => (1 << exponentBits) - 2;

  /// The position of the sign bit.
  int get signShift => precision + exponentBits - 1;

  /// The all-ones exponent field of NaN and the infinities.
  int get exponentMask => (1 << exponentBits) - 1;

  /// Whether the pattern [bits] is finite (its exponent field is not all ones).
  bool isFinite(BigInt bits) =>
      ((bits >> (precision - 1)) & BigInt.from(exponentMask)).toInt() !=
      exponentMask;

  /// Splits a finite pattern into its sign, its significand and the exponent of its unit, so that
  /// the value is `significand * 2^exponent`.
  ({bool negative, BigInt significand, int exponent}) decompose(BigInt bits) {
    final negative = (bits >> signShift).isOdd;
    final biased = ((bits >> (precision - 1)) & BigInt.from(exponentMask))
        .toInt();
    final fraction = bits & ((BigInt.one << (precision - 1)) - BigInt.one);
    if (biased == 0) {
      return (
        negative: negative,
        significand: fraction,
        exponent: minUnitExponent,
      );
    }
    return (
      negative: negative,
      significand: fraction | (BigInt.one << (precision - 1)),
      exponent: biased - bias - (precision - 1),
    );
  }

  /// The pattern of the finite value `significand * 2^exponent` when the format holds exactly that
  /// value, otherwise null. The significand is not negative.
  BigInt? tryExact(bool negative, BigInt significand, int exponent) {
    final sign = negative ? BigInt.one << signShift : BigInt.zero;
    if (significand == BigInt.zero) {
      return sign;
    }
    final trailing = _trailingZeros(significand);
    var sig = significand >> trailing;
    var exp = exponent + trailing;
    final length = sig.bitLength;
    final leading = exp + length - 1;
    if (length > precision || exp < minUnitExponent || leading > bias) {
      return null;
    }
    if (leading >= 1 - bias) {
      final fraction =
          (sig << (precision - length)) &
          ((BigInt.one << (precision - 1)) - BigInt.one);
      return sign | (BigInt.from(leading + bias) << (precision - 1)) | fraction;
    }
    sig = sig << (exp - minUnitExponent);
    exp = minUnitExponent;
    return sign | sig;
  }

  /// The pattern of the format nearest to the positive value `numerator / denominator` (ties to
  /// even), or null when the value rounds to an infinity. A value that rounds to zero gives 0.
  BigInt? roundRational(BigInt numerator, BigInt denominator) {
    if (numerator == BigInt.zero) {
      return BigInt.zero;
    }
    final hidden = BigInt.one << (precision - 1);
    final limit = BigInt.one << precision;
    var unit = numerator.bitLength - denominator.bitLength - precision;
    var quotient = _floorDivide(numerator, denominator, unit);
    if (quotient >= limit) {
      unit++;
      quotient = _floorDivide(numerator, denominator, unit);
    }
    var biased = unit + precision - 1 + bias;
    final subnormal = biased < 1;
    if (subnormal) {
      unit = minUnitExponent;
      quotient = _floorDivide(numerator, denominator, unit);
    }
    final half = _roundingStep(numerator, denominator, unit, quotient);
    if (half > 0 || (half == 0 && quotient.isOdd)) {
      quotient += BigInt.one;
    }
    if (subnormal) {
      return quotient;
    }
    if (quotient >= limit) {
      quotient = hidden;
      biased++;
    }
    if (biased > maxBiasedExponent) {
      return null;
    }
    return (BigInt.from(biased) << (precision - 1)) | (quotient - hidden);
  }

  /// The canonical JSON text of the finite pattern [bits] (`number-text.md` section 3).
  String format(BigInt bits) {
    final parts = decompose(bits);
    if (parts.significand == BigInt.zero) {
      return _layout(parts.negative, '0', 1);
    }
    final shortest = _shortestDigits(parts.significand, parts.exponent);
    return _layout(parts.negative, shortest.digits, shortest.pointPosition);
  }

  /// `floor(numerator / (denominator * 2^unit))`.
  static BigInt _floorDivide(BigInt numerator, BigInt denominator, int unit) =>
      unit >= 0
      ? numerator ~/ (denominator << unit)
      : (numerator << -unit) ~/ denominator;

  /// The sign of `2 * remainder - divisor` for the division `numerator / (denominator * 2^unit)`.
  static int _roundingStep(
    BigInt numerator,
    BigInt denominator,
    int unit,
    BigInt quotient,
  ) {
    final divisor = unit >= 0 ? denominator << unit : denominator;
    final scaled = unit >= 0 ? numerator : numerator << -unit;
    final remainder = scaled - quotient * divisor;
    return (remainder << 1).compareTo(divisor);
  }

  static int _trailingZeros(BigInt value) {
    var count = 0;
    var rest = value;
    while (!rest.isOdd) {
      rest >>= 1;
      count++;
    }
    return count;
  }

  /// The shortest digits that read back as `significand * 2^exponent`, and the position of the
  /// point: the value is `0.d1d2...dk * 10^pointPosition`. Steele and White, free-format, with the
  /// closed interval for an even significand and the open one for an odd one.
  ({String digits, int pointPosition}) _shortestDigits(
    BigInt significand,
    int exponent,
  ) {
    final even = !significand.isOdd;
    final asymmetric =
        significand == (BigInt.one << (precision - 1)) &&
        exponent > minUnitExponent;
    BigInt r;
    BigInt s;
    BigInt mPlus;
    BigInt mMinus;
    if (exponent >= 0) {
      if (asymmetric) {
        r = significand << (exponent + 2);
        s = BigInt.from(4);
        mPlus = BigInt.one << (exponent + 1);
        mMinus = BigInt.one << exponent;
      } else {
        r = significand << (exponent + 1);
        s = BigInt.two;
        mPlus = BigInt.one << exponent;
        mMinus = mPlus;
      }
    } else if (asymmetric) {
      r = significand << 2;
      s = BigInt.one << (2 - exponent);
      mPlus = BigInt.two;
      mMinus = BigInt.one;
    } else {
      r = significand << 1;
      s = BigInt.one << (1 - exponent);
      mPlus = BigInt.one;
      mMinus = BigInt.one;
    }

    // The estimate never exceeds the true decimal exponent; the fix-up below corrects a low one.
    final estimate =
        ((exponent + significand.bitLength - 1) * _log10Of2 - 1e-10).ceil();
    if (estimate >= 0) {
      s *= _pow10(estimate);
    } else {
      final scale = _pow10(-estimate);
      r *= scale;
      mPlus *= scale;
      mMinus *= scale;
    }

    final int pointPosition;
    final comparison = (r + mPlus).compareTo(s);
    if (even ? comparison >= 0 : comparison > 0) {
      pointPosition = estimate + 1;
    } else {
      pointPosition = estimate;
      r *= _ten;
      mPlus *= _ten;
      mMinus *= _ten;
    }

    final digits = StringBuffer();
    while (true) {
      var digit = (r ~/ s).toInt();
      r %= s;
      final low = r.compareTo(mMinus);
      final lowStops = even ? low <= 0 : low < 0;
      final high = (r + mPlus).compareTo(s);
      final highStops = even ? high >= 0 : high > 0;
      if (!lowStops && !highStops) {
        digits.writeCharCode(0x30 + digit);
        r *= _ten;
        mPlus *= _ten;
        mMinus *= _ten;
        continue;
      }
      if (lowStops && highStops) {
        final half = (r << 1).compareTo(s);
        if (half > 0 || (half == 0 && digit.isOdd)) {
          digit++;
        }
      } else if (highStops) {
        digit++;
      }
      digits.writeCharCode(0x30 + digit);
      return (digits: digits.toString(), pointPosition: pointPosition);
    }
  }

  /// Lays the digits out as ECMA-262 `Number::toString` does.
  static String _layout(bool negative, String digits, int pointPosition) {
    final k = digits.length;
    final n = pointPosition;
    final text = StringBuffer();
    if (negative) {
      text.write('-');
    }
    if (k <= n && n <= 21) {
      text
        ..write(digits)
        ..write('0' * (n - k));
    } else if (0 < n && n <= 21) {
      text
        ..write(digits.substring(0, n))
        ..write('.')
        ..write(digits.substring(n));
    } else if (-6 < n && n <= 0) {
      text
        ..write('0.')
        ..write('0' * -n)
        ..write(digits);
    } else {
      text.write(digits[0]);
      if (k > 1) {
        text
          ..write('.')
          ..write(digits.substring(1));
      }
      final exponent = n - 1;
      text
        ..write('e')
        ..write(exponent < 0 ? '-' : '+')
        ..write(exponent.abs());
    }
    return text.toString();
  }
}

final BigInt _ten = BigInt.from(10);

const double _log10Of2 = 0.30102999566398114;

BigInt _pow10(int power) => _ten.pow(power);
