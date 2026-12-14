// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// How an exact decimal operation rounds when it has to drop digits: the one rounding of
/// `divide`, `quantize` and `round`.
enum DecimalRounding {
  /// To the nearest value; a tie goes to the even neighbour (banker's rounding).
  toEven('ToEven'),

  /// To the nearest value; a tie goes away from zero.
  awayFromZero('AwayFromZero'),

  /// Toward zero: the dropped digits are discarded.
  toZero('ToZero'),

  /// Toward positive infinity.
  toPositiveInfinity('ToPositiveInfinity'),

  /// Toward negative infinity.
  toNegativeInfinity('ToNegativeInfinity');

  const DecimalRounding(this.vectorName);

  /// The name the conformance vectors give the mode.
  final String vectorName;
}
