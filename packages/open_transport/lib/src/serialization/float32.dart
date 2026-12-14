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

/// An IEEE 754 binary32 value: the `binary32` slot kind.
///
/// A zero-cost wrapper over the 32 bits, not over a `double`: equality is by bits (negative zero is
/// not equal to positive zero) and a NaN keeps its payload so that a writer can refuse it by name.
/// The wire carries finite values only; the wrapper can still hold NaN and the infinities, which
/// every writer refuses.
final class Float32 {
  const Float32._(this.bits);

  /// The value with exactly these 32 [bits]; throws a [RangeError] outside 0 to 0xffffffff.
  factory Float32.fromBits(int bits) {
    RangeError.checkValueInInterval(bits, 0, 0xffffffff, 'bits');
    return Float32._(bits);
  }

  /// The value equal to [value]; throws a [WireException] unless the double is finite and exactly
  /// a binary32 value (`non-finite` and `range`).
  factory Float32.fromDoubleExact(double value) {
    ensureExactIntegers();
    if (!value.isFinite) {
      throw WireException(WireReason.nonFinite, '$value is not finite');
    }
    final bits = doubleToFloat32Bits(value);
    if (float32BitsToDouble(bits) != value) {
      throw WireException(
        WireReason.range,
        '$value is not exactly a binary32 value',
      );
    }
    return Float32._(bits);
  }

  /// The binary32 value nearest to [value], ties to even. An out-of-range double gives an infinity
  /// and NaN gives NaN, both of which a writer refuses; this is the one lossy conversion in.
  factory Float32.fromDoubleRounded(double value) {
    ensureExactIntegers();
    return Float32._(doubleToFloat32Bits(value));
  }

  /// Reads the canonical JSON text of a binary32 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Float32.parse(String text) {
    final reader = JsonNumberReader();
    final value = reader.parseBinary32(utf8.encode(text));
    if (value == null) {
      throw WireException(
        reader.reason,
        'not a canonical binary32 text: $text',
      );
    }
    return value;
  }

  /// The 32 bits of the value, as an `int` pattern.
  final int bits;

  /// Whether the value is neither NaN nor an infinity.
  bool get isFinite => (bits & 0x7f800000) != 0x7f800000;

  /// Whether the value is negative zero.
  bool get isNegativeZero => bits == 0x80000000;

  /// Whether the value is subnormal (not zero, with a zero exponent field).
  bool get isSubnormal => (bits & 0x7f800000) == 0 && (bits & 0x007fffff) != 0;

  /// The same value as a `double`, which is exact.
  double toDouble() {
    ensureExactIntegers();
    return float32BitsToDouble(bits);
  }

  @override
  bool operator ==(Object other) => other is Float32 && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  /// The canonical JSON text, or `NaN`, `Infinity` or `-Infinity` for a value the wire refuses.
  @override
  String toString() {
    ensureExactIntegers();
    if (!isFinite) {
      return (bits & 0x007fffff) != 0
          ? 'NaN'
          : ((bits & 0x80000000) != 0 ? '-Infinity' : 'Infinity');
    }
    return BinaryFormat.binary32.format(BigInt.from(bits));
  }
}
