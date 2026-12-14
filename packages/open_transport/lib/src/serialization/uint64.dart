// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'bits.dart';
import 'exact_integers.dart';
import 'json_number_reader.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// An unsigned 64-bit integer: the `uint64` slot kind.
///
/// A Dart `int` is signed, so this is a zero-cost wrapper over the 64 bits of the value. Values
/// from 2^63 up are negative as an `int` and are what [bits] returns. Equality and ordering of the
/// wrapper are by the unsigned value.
final class Uint64 implements Comparable<Uint64> {
  /// The value with exactly these 64 [bits]; a pattern with the top bit set is a value from 2^63 up.
  const Uint64.fromBits(this.bits);

  /// The value of the non-negative [value]; throws a [WireException] (`range`) for a negative one.
  factory Uint64.fromInt(int value) {
    if (value < 0) {
      throw WireException(WireReason.range, '$value is not a uint64');
    }
    return Uint64.fromBits(value);
  }

  /// The value of [value]; throws a [WireException] (`range`) outside 0 to 2^64 - 1.
  factory Uint64.fromBigInt(BigInt value) {
    if (value.isNegative || value > mask64) {
      throw WireException(WireReason.range, '$value is not a uint64');
    }
    return Uint64.fromBits(lowBits(value));
  }

  /// Reads the canonical JSON integer text of a uint64 and refuses every other text with a
  /// [WireException] that carries the reason.
  factory Uint64.parse(String text) {
    final reader = JsonNumberReader();
    final value = reader.parseUint64(utf8.encode(text));
    if (value == null) {
      throw WireException(reader.reason, 'not a canonical uint64 text: $text');
    }
    return value;
  }

  /// The smallest value, 0.
  static const Uint64 minValue = Uint64.fromBits(0);

  /// The largest value, 2^64 - 1.
  static const Uint64 maxValue = Uint64.fromBits(-1);

  /// The 64 bits of the value, as an `int` pattern.
  final int bits;

  /// The exact value as a [BigInt].
  BigInt toBigInt() => unsignedToBigInt(bits);

  /// The value as an `int`; throws a [WireException] (`range`) from 2^63 up.
  int toInt() {
    if (bits < 0) {
      throw WireException(
        WireReason.range,
        '${toBigInt()} does not fit an int',
      );
    }
    return bits;
  }

  /// Orders by the unsigned value: negative, zero or positive.
  @override
  int compareTo(Uint64 other) =>
      bits == other.bits ? 0 : (unsignedLess(bits, other.bits) ? -1 : 1);

  @override
  bool operator ==(Object other) => other is Uint64 && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  /// The canonical JSON text, the decimal digits of the unsigned value.
  @override
  String toString() {
    ensureExactIntegers();
    return bits >= 0 ? bits.toString() : toBigInt().toString();
  }
}
