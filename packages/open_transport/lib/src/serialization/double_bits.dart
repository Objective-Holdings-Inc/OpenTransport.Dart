// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'bits.dart';

final ByteData _scratch = ByteData(8);

/// The IEEE binary64 pattern of [value] as an `int` pattern.
int doubleToBits(double value) {
  _scratch.setFloat64(0, value);
  return _scratch.getInt64(0);
}

/// The double with the binary64 pattern [bits].
double bitsToDouble(int bits) {
  _scratch.setInt64(0, bits);
  return _scratch.getFloat64(0);
}

/// The IEEE binary32 pattern nearest to [value] (ties to even), as a non-negative `int`.
int doubleToFloat32Bits(double value) {
  _scratch.setFloat32(0, value);
  return _scratch.getUint32(0);
}

/// The double with the binary32 pattern [bits], which is exact.
double float32BitsToDouble(int bits) {
  _scratch.setUint32(0, bits);
  return _scratch.getFloat32(0);
}

/// The binary64 pattern of [value] as an unsigned [BigInt].
BigInt doubleToBigIntBits(double value) =>
    unsignedToBigInt(doubleToBits(value));
