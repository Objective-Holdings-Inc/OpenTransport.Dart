// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'bits.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// The shape of one IEEE 754 decimal interchange format in the BID (binary integer decimal)
/// encoding, and the strict rules the wire adds to it (`number-text.md` section 5).
///
/// The validators decide from the bit patterns with integer arithmetic only, so a read allocates
/// nothing; [decode] and [compose] work on [BigInt] for the exact helpers.
enum DecimalFormat {
  /// decimal32: 4 bytes, 7 digits.
  decimal32(32, 7, -101, 90, 101, 8, 15),

  /// decimal64: 8 bytes, 16 digits.
  decimal64(64, 16, -398, 369, 398, 10, 24),

  /// decimal128: 16 bytes, 34 digits.
  decimal128(128, 34, -6176, 6111, 6176, 14, 42);

  const DecimalFormat(
    this.width,
    this.digits,
    this.minExponent,
    this.maxExponent,
    this.bias,
    this.exponentBits,
    this.maxTextLength,
  );

  /// The width in bits.
  final int width;

  /// The number of digits p of the coefficient.
  final int digits;

  /// The smallest exponent q.
  final int minExponent;

  /// The largest exponent q.
  final int maxExponent;

  /// The bias of the encoded exponent.
  final int bias;

  /// The width of the encoded exponent field.
  final int exponentBits;

  /// The length of the longest canonical JSON text, in bytes.
  final int maxTextLength;

  /// The width of the small-form coefficient field, `width - 1 - exponentBits`.
  int get coefficientBits => width - 1 - exponentBits;

  /// 10 to the power of [digits]: the first coefficient the format cannot hold.
  BigInt get limit => BigInt.from(10).pow(digits);

  /// Whether the datum exists in the format: a coefficient below 10^p and an exponent in range.
  bool contains(BigInt coefficient, int exponent) =>
      !coefficient.isNegative &&
      coefficient < limit &&
      exponent >= minExponent &&
      exponent <= maxExponent;

  /// Splits the pattern [bits] into its datum: the sign, the coefficient and the exponent.
  ///
  /// Returns the reason the pattern is refused: `non-finite` for NaN and the infinities,
  /// `non-canonical` for a coefficient of 10^p or more (and for any decimal128 large form),
  /// `negative-zero` for a negative zero (the datum is still given), otherwise `none`.
  ({WireReason reason, bool negative, BigInt coefficient, int exponent}) decode(
    BigInt bits,
  ) {
    final negative = (bits >> (width - 1)).isOdd;
    final combination = ((bits >> (width - 6)) & BigInt.from(0x1f)).toInt();
    if (combination >= 30) {
      return (
        reason: WireReason.nonFinite,
        negative: negative,
        coefficient: BigInt.zero,
        exponent: 0,
      );
    }
    final t = coefficientBits;
    final exponentMask = (BigInt.one << exponentBits) - BigInt.one;
    final BigInt coefficient;
    final int encoded;
    if (combination >= 24) {
      encoded = ((bits >> (t - 2)) & exponentMask).toInt();
      coefficient =
          (BigInt.one << t) | (bits & ((BigInt.one << (t - 2)) - BigInt.one));
    } else {
      encoded = ((bits >> t) & exponentMask).toInt();
      coefficient = bits & ((BigInt.one << t) - BigInt.one);
    }
    final exponent = encoded - bias;
    if (coefficient >= limit) {
      return (
        reason: WireReason.nonCanonical,
        negative: negative,
        coefficient: coefficient,
        exponent: exponent,
      );
    }
    final reason = negative && coefficient == BigInt.zero
        ? WireReason.negativeZero
        : WireReason.none;
    return (
      reason: reason,
      negative: negative,
      coefficient: coefficient,
      exponent: exponent,
    );
  }

  /// The datum of the pattern [bits], a negative zero included; throws a [WireException] for the
  /// patterns that hold no datum (`non-finite` and `non-canonical`).
  ({bool negative, BigInt coefficient, int exponent}) datumOf(BigInt bits) {
    final decoded = decode(bits);
    if (decoded.reason == WireReason.nonFinite ||
        decoded.reason == WireReason.nonCanonical) {
      throw WireException(
        decoded.reason,
        'the bits 0x${bits.toRadixString(16)} hold no decimal datum',
      );
    }
    return (
      negative: decoded.negative,
      coefficient: decoded.coefficient,
      exponent: decoded.exponent,
    );
  }

  /// The canonical pattern of a datum that exists in the format (see [contains]).
  BigInt compose(bool negative, BigInt coefficient, int exponent) {
    final sign = negative ? BigInt.one << (width - 1) : BigInt.zero;
    final biased = BigInt.from(exponent + bias);
    final t = coefficientBits;
    if (coefficient < (BigInt.one << t)) {
      return sign | (biased << t) | coefficient;
    }
    return sign |
        (BigInt.from(3) << (width - 3)) |
        (biased << (t - 2)) |
        (coefficient - (BigInt.one << t));
  }
}

const int _limit32 = 10000000;
const int _limit64 = 10000000000000000;

/// The strict check of a decimal32 pattern (an unsigned 32-bit `int`): `none`, `non-finite`,
/// `non-canonical` or `negative-zero`.
WireReason validateDecimal32(int bits) {
  final combination = (bits >> 26) & 0x1f;
  if (combination >= 30) {
    return WireReason.nonFinite;
  }
  final coefficient = combination >= 24
      ? (1 << 23) | (bits & 0x1fffff)
      : bits & 0x7fffff;
  if (coefficient >= _limit32) {
    return WireReason.nonCanonical;
  }
  return (bits >> 31) != 0 && coefficient == 0
      ? WireReason.negativeZero
      : WireReason.none;
}

/// The strict check of a decimal64 pattern: `none`, `non-finite`, `non-canonical` or
/// `negative-zero`.
WireReason validateDecimal64(int bits) {
  final combination = (bits >>> 58) & 0x1f;
  if (combination >= 30) {
    return WireReason.nonFinite;
  }
  final coefficient = combination >= 24
      ? (1 << 53) | (bits & 0x7ffffffffffff)
      : bits & 0x1fffffffffffff;
  if (coefficient >= _limit64) {
    return WireReason.nonCanonical;
  }
  return bits < 0 && coefficient == 0
      ? WireReason.negativeZero
      : WireReason.none;
}

/// The high 49 bits of 10^34 and its low 64 bits.
const int _limit128Hi = 0x1ED09BEAD87C0;
const int _limit128Lo = 0x378D8E6400000000;

/// The strict check of a decimal128 pattern given as its two halves: `none`, `non-finite`,
/// `non-canonical` or `negative-zero`.
WireReason validateDecimal128(int hi, int lo) {
  final combination = (hi >>> 58) & 0x1f;
  if (combination >= 30) {
    return WireReason.nonFinite;
  }
  // The large form always holds a coefficient of 2^113 or more, which is above 10^34.
  if (combination >= 24) {
    return WireReason.nonCanonical;
  }
  final coefficientHi = hi & 0x1ffffffffffff;
  if (coefficientHi > _limit128Hi ||
      (coefficientHi == _limit128Hi && !unsignedLess(lo, _limit128Lo))) {
    return WireReason.nonCanonical;
  }
  return hi < 0 && coefficientHi == 0 && lo == 0
      ? WireReason.negativeZero
      : WireReason.none;
}
