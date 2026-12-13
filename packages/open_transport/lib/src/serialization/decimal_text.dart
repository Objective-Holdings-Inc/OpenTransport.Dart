// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The to-scientific-string text of a decimal datum (`number-text.md` section 4.1).
///
/// [digits] are the decimal digits of the coefficient without leading zeros (`0` for zero). The
/// sign is written only when [negative] is set; the caller folds a negative zero before it gets here.
String decimalText(bool negative, String digits, int exponent) {
  final length = digits.length;
  final adjusted = exponent + (length - 1);
  final text = StringBuffer();
  if (negative) {
    text.write('-');
  }
  if (exponent <= 0 && adjusted >= -6) {
    if (exponent == 0) {
      text.write(digits);
    } else {
      final before = length + exponent;
      if (before > 0) {
        text
          ..write(digits.substring(0, before))
          ..write('.')
          ..write(digits.substring(before));
      } else {
        text
          ..write('0.')
          ..write('0' * -before)
          ..write(digits);
      }
    }
  } else {
    text.write(digits[0]);
    if (length > 1) {
      text
        ..write('.')
        ..write(digits.substring(1));
    }
    text
      ..write('E')
      ..write(adjusted >= 0 ? '+' : '-')
      ..write(adjusted.abs());
  }
  return text.toString();
}
