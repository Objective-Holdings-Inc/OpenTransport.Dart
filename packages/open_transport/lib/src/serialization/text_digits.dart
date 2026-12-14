// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Digit helpers shared by the text forms of the date and time kinds.
library;

/// The value of the two ASCII digits at [index] of [text], or -1 when either is not a digit.
int twoDigits(List<int> text, int index) {
  final tens = text[index] - 0x30;
  final ones = text[index + 1] - 0x30;
  return tens < 0 || tens > 9 || ones < 0 || ones > 9 ? -1 : tens * 10 + ones;
}

/// Writes [value] (0 to 99) as two ASCII digits into [target] at [index].
void writeTwoDigits(List<int> target, int index, int value) {
  target[index] = 0x30 + value ~/ 10;
  target[index + 1] = 0x30 + value % 10;
}
