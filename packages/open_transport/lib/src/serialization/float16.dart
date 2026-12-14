// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'binary_format.dart';
import 'double_bits.dart';
import 'exact_integers.dart';
import 'json_number_reader.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// An IEEE 754 binary16 value: the `binary16` slot kind.
///
/// Dart has no half-precision type, so this is a zero-cost wrapper over the 16 bits. Equality is by
/// bits, so negative zero is not equal to positive zero. The wire carries finite values only;
/// the wrapper can still hold NaN and the infinities, which every writer refuses.
final class Float16 {
  const Float16._(this.bits);

  /// The value with exactly these 16 [bits]; throws a [RangeError] outside 0 to 0xffff.
  factory Float16.fromBits(int bits) {
    RangeError.checkValueInInterval(bits, 0, 0xffff, 'bits');
    return Float16._(bits);
  }

  /// The value equal to [value]; throws a [WireException] unless the double is finite and exactly
  /// representable in binary16 (`non-finite` and `range`).
  factory Float16.fromDoubleExact(double value) {
    ensureExactIntegers();
    if (!value.isFinite) {
      throw WireException(WireReason.nonFinite, '$value is not finite');
    }
    final parts = BinaryFormat.binary64.decompose(doubleToBigIntBits(value));
    final bits = BinaryFormat.binary16.tryExact(
      parts.negative,
      parts.significand,
      parts.exponent,
    );
    if (bits == null) {
      throw WireException(
        WireReason.range,
        '$value is not exactly a binary16 value',
      );
    }
    return Float16._(bits.toInt());
  }

  /// Reads the canonical JSON text of a binary16 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Float16.parse(String text) {
    final reader = JsonNumberReader();
    final value = reader.parseBinary16(utf8.encode(text));
    if (value == null) {
      throw WireException(
        reader.reason,
        'not a canonical binary16 text: $text',
      );
    }
    return value;
  }

  /// The 16 bits of the value, as an `int` pattern.
  final int bits;

  /// Whether the value is neither NaN nor an infinity.
  bool get isFinite => (bits & 0x7c00) != 0x7c00;

  /// Whether the value is negative zero.
  bool get isNegativeZero => bits == 0x8000;

  /// Whether the value is subnormal (not zero, with a zero exponent field).
  bool get isSubnormal => (bits & 0x7c00) == 0 && (bits & 0x03ff) != 0;

  /// The same value as a `double`, which is exact.
  double toDouble() {
    if (!isFinite) {
      return (bits & 0x03ff) != 0
          ? double.nan
          : ((bits & 0x8000) != 0 ? double.negativeInfinity : double.infinity);
    }
    final parts = BinaryFormat.binary16.decompose(BigInt.from(bits));
    final magnitude = parts.significand.toInt() * _powerOfTwo(parts.exponent);
    return parts.negative ? -magnitude : magnitude;
  }

  @override
  bool operator ==(Object other) => other is Float16 && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  /// The canonical JSON text, or `NaN`, `Infinity` or `-Infinity` for a value the wire refuses.
  @override
  String toString() {
    ensureExactIntegers();
    if (!isFinite) {
      return (bits & 0x03ff) != 0
          ? 'NaN'
          : ((bits & 0x8000) != 0 ? '-Infinity' : 'Infinity');
    }
    return BinaryFormat.binary16.format(BigInt.from(bits));
  }
}

/// The double `2^exponent` for an exponent in the normal range of a double.
double _powerOfTwo(int exponent) => bitsToDouble((exponent + 1023) << 52);
