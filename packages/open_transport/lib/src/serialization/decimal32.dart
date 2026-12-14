// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'decimal128.dart';
import 'decimal_format.dart';
import 'decimal_text.dart';
import 'decimal_value.dart';
import 'exact_integers.dart';
import 'json_number_reader.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// An IEEE 754-2008 decimal32 value in the BID encoding: the `decimal32` slot kind.
///
/// A zero-cost wrapper over the 32 bits. A datum is a sign, a coefficient of at most 7 digits and an
/// exponent from -101 to 90; data of equal value and different exponents (`1.50` and `1.5`) are
/// distinct data. `==`, [hashCode] and [compareTo] are by value, as in C# (`1.50 == 1.5`), and
/// [sameDatum] is the identity of the bits that a round trip keeps. The wrapper can hold NaN,
/// infinities and other patterns that are no datum; the wire refuses them, and such a pattern equals
/// only the very same bits.
final class Decimal32 implements Comparable<Decimal32> {
  const Decimal32._(this.bits);

  /// The value with exactly these 32 [bits]; throws a [RangeError] outside 0 to 0xffffffff.
  factory Decimal32.fromBits(int bits) {
    RangeError.checkValueInInterval(bits, 0, 0xffffffff, 'bits');
    return Decimal32._(bits);
  }

  /// The value of the datum; throws a [WireException] (`range`) when the format has no such datum.
  /// A negative zero is a datum here; the writers fold it.
  factory Decimal32.fromDatum({
    required bool negative,
    required BigInt coefficient,
    required int exponent,
  }) {
    ensureExactIntegers();
    if (!DecimalFormat.decimal32.contains(coefficient, exponent)) {
      throw WireException(
        WireReason.range,
        'no decimal32 holds the coefficient $coefficient and the exponent $exponent',
      );
    }
    return Decimal32._(
      DecimalFormat.decimal32.compose(negative, coefficient, exponent).toInt(),
    );
  }

  /// Reads the canonical JSON text of a decimal32 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Decimal32.parse(String text) {
    final reader = JsonNumberReader();
    final value = reader.parseDecimal32(utf8.encode(text));
    if (value == null) {
      throw WireException(
        reader.reason,
        'not a canonical decimal32 text: $text',
      );
    }
    return value;
  }

  /// The 32 bits of the value, as an `int` pattern.
  final int bits;

  /// Whether the value is neither NaN nor an infinity.
  bool get isFinite => ((bits >> 26) & 0x1f) < 30;

  /// The sign of the datum, set for a negative zero too. Throws a [WireException] when the bits
  /// hold no datum.
  bool get isNegative => _datum.negative;

  /// The coefficient of the datum. Throws a [WireException] when the bits hold no datum.
  BigInt get coefficient => _datum.coefficient;

  /// The exponent of the datum. Throws a [WireException] when the bits hold no datum.
  int get exponent => _datum.exponent;

  /// The same datum as a decimal128, which holds every decimal32 datum. Throws a [WireException]
  /// when the bits hold no datum.
  Decimal128 toDecimal128() => Decimal128.fromDatum(
    negative: isNegative,
    coefficient: coefficient,
    exponent: exponent,
  );

  ({bool negative, BigInt coefficient, int exponent}) get _datum =>
      DecimalFormat.decimal32.datumOf(BigInt.from(bits));

  /// Compares by value, not by datum: `1.50` and `1.5` compare equal. Throws a [WireException]
  /// when either value holds no datum.
  @override
  int compareTo(Decimal32 other) =>
      toDecimal128().compareTo(other.toDecimal128());

  /// Whether [other] is the very same datum, the bits included: `1.50` is not the same datum as
  /// `1.5`, and a negative zero is not the same datum as zero, though they are equal by `==`.
  bool sameDatum(Decimal32 other) => other.bits == bits;

  /// Equal by value (see [compareTo]); a pattern that holds no datum equals only the same bits.
  @override
  bool operator ==(Object other) =>
      other is Decimal32 &&
      decimalValueEquals(
        DecimalFormat.decimal32,
        BigInt.from(bits),
        BigInt.from(other.bits),
      );

  @override
  int get hashCode =>
      decimalValueHash(DecimalFormat.decimal32, BigInt.from(bits));

  /// The canonical JSON text (a negative zero is written as zero), or `NaN`, `Infinity`,
  /// `-Infinity` or `invalid(0x...)` for a pattern the wire refuses.
  @override
  String toString() {
    ensureExactIntegers();
    final decoded = DecimalFormat.decimal32.decode(BigInt.from(bits));
    switch (decoded.reason) {
      case WireReason.none:
      case WireReason.negativeZero:
        return decimalText(
          decoded.negative && decoded.reason == WireReason.none,
          decoded.coefficient.toString(),
          decoded.exponent,
        );
      case WireReason.nonFinite:
        return bits & 0x04000000 != 0
            ? 'NaN'
            : (decoded.negative ? '-Infinity' : 'Infinity');
      default:
        return 'invalid(0x${bits.toRadixString(16)})';
    }
  }
}
