// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'bits.dart';
import 'exact_integers.dart';
import 'json_number_reader.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

final BigInt _maxValue = (BigInt.one << 128) - BigInt.one;

/// An unsigned 128-bit integer: the `uint128` slot kind.
///
/// Held as two 64-bit patterns, the high and the low half of the unsigned value. There is no
/// arithmetic: convert with [toBigInt] and back with [Uint128.fromBigInt].
final class Uint128 {
  /// The value with these 64-bit patterns, each read as unsigned.
  ///
  /// Const so a generated constructor default can name it (OT-CAT-110), so it cannot call
  /// `ensureExactIntegers`; every other factory and [toBigInt] (and with it [toString]) refuse to start
  /// under dart2js, as readers and writers do (a wrong-value guard; dart2js is unsupported for 1.0).
  const Uint128.fromParts(this.hi, this.lo);

  /// The value of [value]; throws a [WireException] (`range`) outside 0 to 2^128 - 1.
  factory Uint128.fromBigInt(BigInt value) {
    ensureExactIntegers();
    if (value.isNegative || value > _maxValue) {
      throw WireException(WireReason.range, '$value is not a uint128');
    }
    return Uint128.fromParts(highBits(value), lowBits(value));
  }

  /// The value of the non-negative [value]; throws a [WireException] (`range`) for a negative one.
  factory Uint128.fromInt(int value) {
    ensureExactIntegers();
    if (value < 0) {
      throw WireException(WireReason.range, '$value is not a uint128');
    }
    return Uint128.fromParts(0, value);
  }

  /// Reads the canonical JSON integer text of a uint128 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Uint128.parse(String text) {
    ensureExactIntegers();
    final reader = JsonNumberReader();
    final value = reader.parseUint128(utf8.encode(text));
    if (value == null) {
      throw WireException(reader.reason, 'not a canonical uint128 text: $text');
    }
    return value;
  }

  /// The high 64 bits, as an `int` pattern.
  final int hi;

  /// The low 64 bits, as an `int` pattern.
  final int lo;

  /// The exact value as a [BigInt].
  BigInt toBigInt() {
    ensureExactIntegers();
    return unsigned128(hi, lo);
  }

  /// Orders by value: negative, zero or positive.
  int compareTo(Uint128 other) => toBigInt().compareTo(other.toBigInt());

  @override
  bool operator ==(Object other) =>
      other is Uint128 && other.hi == hi && other.lo == lo;

  @override
  int get hashCode => Object.hash(hi, lo);

  /// The canonical JSON text, the decimal digits of the value.
  @override
  String toString() => toBigInt().toString();
}
