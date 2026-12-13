// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Helpers over the bit patterns of 64-bit integers, shared by the wide value types, the readers and
/// the writers. Everything here relies on `int` being a signed 64-bit integer with wrap-around
/// (the Dart VM and dart2wasm; see `ensureExactIntegers`).
library;

/// The smallest `int`, `-2^63`, which is also the bit pattern `0x8000000000000000`.
const int minInt64 = 1 << 63;

/// `2^64 - 1` as a [BigInt].
final BigInt mask64 = (BigInt.one << 64) - BigInt.one;

/// Whether [a] is below [b] when both are read as unsigned 64-bit patterns.
bool unsignedLess(int a, int b) => (a ^ minInt64) < (b ^ minInt64);

/// The unsigned 64-bit value of the pattern [bits].
BigInt unsignedToBigInt(int bits) => BigInt.from(bits) & mask64;

/// The signed 64-bit value of the pattern [bits], as a [BigInt].
BigInt signedToBigInt(int bits) => BigInt.from(bits);

/// The low 64 bits of [value] as an `int` pattern.
int lowBits(BigInt value) => value.toUnsigned(64).toSigned(64).toInt();

/// The bits 64 to 127 of [value] as an `int` pattern.
int highBits(BigInt value) => lowBits(value >> 64);

/// The unsigned 128-bit value of the pair of patterns.
BigInt unsigned128(int hi, int lo) =>
    (unsignedToBigInt(hi) << 64) | unsignedToBigInt(lo);

/// The signed 128-bit value (two's complement) of the pair of patterns.
BigInt signed128(int hi, int lo) =>
    (signedToBigInt(hi) << 64) | unsignedToBigInt(lo);
