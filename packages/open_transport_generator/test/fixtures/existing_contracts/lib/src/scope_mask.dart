// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// A flags type of the catalog with the underlying kind `uint64` and a member on bit 63, written by hand as an extension
/// type over `int` (the shape the generator writes in its default mode, but for the kind of error `fromBits` throws): the
/// integer is the 64-bit pattern, so `high` is negative.
extension type const ScopeMask._(int bits) {
  /// The value of the wire integer [bits] (a 64-bit pattern); throws an [ArgumentError] for an undeclared bit. A `static`
  /// method, not a constructor: the codec calls `ScopeMask.fromBits(raw)` either way.
  static ScopeMask fromBits(int bits) {
    if (bits & ~_mask != 0) {
      throw ArgumentError.value(bits, 'bits', 'has an undeclared bit');
    }
    return ScopeMask._(bits);
  }

  /// Bit 0.
  static const ScopeMask low = ScopeMask._(1);

  /// Bit 63.
  static const ScopeMask high = ScopeMask._(0x80000000 << 32);

  static const int _mask = 1 | 0x80000000 << 32;
}
