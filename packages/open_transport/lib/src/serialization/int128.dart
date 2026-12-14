// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'bits.dart';
import 'exact_integers.dart';
import 'json_number_reader.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

final BigInt _minValue = -(BigInt.one << 127);
final BigInt _maxValue = (BigInt.one << 127) - BigInt.one;

/// A signed 128-bit integer: the `int128` slot kind.
///
/// Held as two 64-bit patterns. The value is the two's complement number whose high 64 bits are
/// [hi] and whose low 64 bits are [lo]. There is no arithmetic: convert with [toBigInt] and back
/// with [Int128.fromBigInt].
final class Int128 {
  /// The value with these 64-bit patterns: [hi] is the signed high half, [lo] the low half.
  ///
  /// Const so a generated constructor default can name it (OT-CAT-110), so it cannot call
  /// `ensureExactIntegers`; every other factory and [toBigInt] (and with it [toString]) refuse to start
  /// under dart2js, as readers and writers do (a wrong-value guard; dart2js is unsupported for 1.0).
  const Int128.fromParts(this.hi, this.lo);

  /// The value of [value]; throws a [WireException] (`range`) outside -2^127 to 2^127 - 1.
  factory Int128.fromBigInt(BigInt value) {
    ensureExactIntegers();
    if (value < _minValue || value > _maxValue) {
      throw WireException(WireReason.range, '$value is not an int128');
    }
    return Int128.fromParts(highBits(value), lowBits(value));
  }

  /// The value of [value].
  factory Int128.fromInt(int value) {
    ensureExactIntegers();
    return Int128.fromParts(value < 0 ? -1 : 0, value);
  }

  /// Reads the canonical JSON integer text of an int128 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Int128.parse(String text) {
    ensureExactIntegers();
    final reader = JsonNumberReader();
    final value = reader.parseInt128(utf8.encode(text));
    if (value == null) {
      throw WireException(reader.reason, 'not a canonical int128 text: $text');
    }
    return value;
  }

  /// The signed high 64 bits.
  final int hi;

  /// The low 64 bits, as an `int` pattern.
  final int lo;

  /// The exact value as a [BigInt].
  BigInt toBigInt() {
    ensureExactIntegers();
    return signed128(hi, lo);
  }

  /// Orders by value: negative, zero or positive.
  int compareTo(Int128 other) => toBigInt().compareTo(other.toBigInt());

  @override
  bool operator ==(Object other) =>
      other is Int128 && other.hi == hi && other.lo == lo;

  @override
  int get hashCode => Object.hash(hi, lo);

  /// The canonical JSON text, the decimal digits of the value.
  @override
  String toString() => toBigInt().toString();
}
