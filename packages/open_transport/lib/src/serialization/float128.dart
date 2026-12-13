// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'binary_format.dart';
import 'bits.dart';
import 'double_bits.dart';
import 'exact_integers.dart';
import 'json_number_reader.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// An IEEE 754 binary128 value: the `binary128` slot kind.
///
/// Held as the two 64-bit patterns of the 128 bits, [hi] first. Equality is by bits (negative zero
/// is not equal to positive zero). The wire carries finite values only; the wrapper can still hold
/// NaN and the infinities, which every writer refuses. There is no arithmetic.
final class Float128 {
  /// The value with these 64-bit patterns: [hi] holds the sign, the exponent and the top of the
  /// fraction, [lo] the low 64 bits of the fraction.
  Float128.fromParts(this.hi, this.lo) {
    ensureExactIntegers();
  }

  /// The value equal to [value]; throws a [WireException] (`non-finite`) for NaN and the
  /// infinities. Every finite double is exact in binary128.
  factory Float128.fromDoubleExact(double value) {
    if (!value.isFinite) {
      throw WireException(WireReason.nonFinite, '$value is not finite');
    }
    final parts = BinaryFormat.binary64.decompose(doubleToBigIntBits(value));
    final bits = BinaryFormat.binary128.tryExact(
      parts.negative,
      parts.significand,
      parts.exponent,
    )!;
    return Float128.fromParts(highBits(bits), lowBits(bits));
  }

  /// Reads the canonical JSON text of a binary128 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Float128.parse(String text) {
    final reader = JsonNumberReader();
    final value = reader.parseBinary128(utf8.encode(text));
    if (value == null) {
      throw WireException(
        reader.reason,
        'not a canonical binary128 text: $text',
      );
    }
    return value;
  }

  /// The high 64 bits, as an `int` pattern.
  final int hi;

  /// The low 64 bits, as an `int` pattern.
  final int lo;

  /// The 128 bits as an unsigned [BigInt].
  BigInt get bits => unsigned128(hi, lo);

  /// Whether the value is neither NaN nor an infinity.
  bool get isFinite => ((hi >>> 48) & 0x7fff) != 0x7fff;

  /// Whether the value is negative zero.
  bool get isNegativeZero => hi == minInt64 && lo == 0;

  /// Whether the value is subnormal (not zero, with a zero exponent field).
  bool get isSubnormal =>
      ((hi >>> 48) & 0x7fff) == 0 &&
      ((hi & 0x0000ffffffffffff) != 0 || lo != 0);

  /// The nearest `double` (ties to even); this is the lossy conversion out and is named for it.
  /// A value above the largest double gives an infinity; NaN gives NaN.
  double toDoubleRounded() {
    final negative = hi < 0;
    if (!isFinite) {
      if ((hi & 0x0000ffffffffffff) != 0 || lo != 0) {
        return double.nan;
      }
      return negative ? double.negativeInfinity : double.infinity;
    }
    final parts = BinaryFormat.binary128.decompose(bits);
    final numerator = parts.exponent >= 0
        ? parts.significand << parts.exponent
        : parts.significand;
    final denominator = parts.exponent >= 0
        ? BigInt.one
        : BigInt.one << -parts.exponent;
    final rounded = BinaryFormat.binary64.roundRational(numerator, denominator);
    final magnitude = rounded == null
        ? double.infinity
        : bitsToDouble(lowBits(rounded));
    return negative ? -magnitude : magnitude;
  }

  @override
  bool operator ==(Object other) =>
      other is Float128 && other.hi == hi && other.lo == lo;

  @override
  int get hashCode => Object.hash(hi, lo);

  /// The canonical JSON text, or `NaN`, `Infinity` or `-Infinity` for a value the wire refuses.
  @override
  String toString() {
    if (!isFinite) {
      if ((hi & 0x0000ffffffffffff) != 0 || lo != 0) {
        return 'NaN';
      }
      return hi < 0 ? '-Infinity' : 'Infinity';
    }
    return BinaryFormat.binary128.format(bits);
  }
}
