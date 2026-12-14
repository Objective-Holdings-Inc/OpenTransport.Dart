// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'decimal_format.dart';
import 'wire_reason.dart';

/// The value of a decimal pattern in one canonical shape, so that equality and hashing by value
/// agree with `compareTo`: the sign, the coefficient with its trailing decimal zeros removed and the
/// exponent raised to match. Every member of a cohort (`1.50`, `1.5`, `15E-1`) has the same key, and
/// so do `0E+0` and a negative zero. A pattern that is no datum (NaN, an infinity, a coefficient of
/// 10^p or more) has no value and gives null.
({bool negative, BigInt coefficient, int exponent})? decimalValueKey(
  DecimalFormat format,
  BigInt bits,
) {
  final decoded = format.decode(bits);
  if (decoded.reason == WireReason.nonFinite ||
      decoded.reason == WireReason.nonCanonical) {
    return null;
  }
  var coefficient = decoded.coefficient;
  if (coefficient == BigInt.zero) {
    return (negative: false, coefficient: BigInt.zero, exponent: 0);
  }
  final ten = BigInt.from(10);
  var exponent = decoded.exponent;
  while (coefficient.remainder(ten) == BigInt.zero) {
    coefficient ~/= ten;
    exponent++;
  }
  return (
    negative: decoded.negative,
    coefficient: coefficient,
    exponent: exponent,
  );
}

/// Whether two patterns of [format] hold the same value: the same key, or (for patterns that hold
/// no datum) the very same bits.
bool decimalValueEquals(DecimalFormat format, BigInt a, BigInt b) {
  if (a == b) {
    return true;
  }
  final left = decimalValueKey(format, a);
  final right = decimalValueKey(format, b);
  return left != null && right != null && left == right;
}

/// The hash that goes with [decimalValueEquals].
int decimalValueHash(DecimalFormat format, BigInt bits) =>
    decimalValueKey(format, bits)?.hashCode ?? bits.hashCode;
