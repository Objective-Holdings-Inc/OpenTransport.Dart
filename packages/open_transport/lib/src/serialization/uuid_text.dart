// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:uuid/uuid_value.dart';

/// The length of the canonical text of a uuid, in characters.
const int uuidTextLength = 36;

const String _hexDigits = '0123456789abcdef';

/// Whether [index] of the canonical text holds a hyphen.
bool _isHyphen(int index) =>
    index == 8 || index == 13 || index == 18 || index == 23;

/// The value of a lowercase hex digit, or -1 for any other character.
int _lowerHexValue(int digit) {
  if (digit >= 0x30 && digit <= 0x39) {
    return digit - 0x30;
  }
  return digit >= 0x61 && digit <= 0x66 ? digit - 0x61 + 10 : -1;
}

/// The value of a hex digit of either case, or -1 for any other character.
int _anyHexValue(int digit) {
  final lower = _lowerHexValue(digit);
  return lower >= 0 || digit < 0x41 || digit > 0x46 ? lower : digit - 0x41 + 10;
}

/// Writes the canonical lowercase text of the 128 bits [hi] and [lo] (the first and the last 8 bytes
/// in RFC 9562 order, as 64-bit `int` patterns) into [target] at [offset] ([uuidTextLength] bytes).
void formatUuidInto(int hi, int lo, Uint8List target, int offset) {
  var at = offset;
  for (var i = 0; i < 32; i++) {
    if (i == 8 || i == 12 || i == 16 || i == 20) {
      target[at++] = 0x2d;
    }
    final word = i < 16 ? hi : lo;
    final shift = 60 - (i % 16) * 4;
    target[at++] = _hexDigits.codeUnitAt((word >>> shift) & 0xf);
  }
}

/// The canonical lowercase text of the 128 bits [hi] and [lo].
String uuidTextOf(int hi, int lo) {
  final text = Uint8List(uuidTextLength);
  formatUuidInto(hi, lo, text, 0);
  return String.fromCharCodes(text);
}

/// Whether the characters of [text] from [start] to [end] are the canonical text of a uuid
/// (OT-WIRE-405): 8, 4, 4, 4 and 12 lowercase hex digits joined by `-`. Uppercase, braces, no
/// hyphens, a `urn:uuid:` prefix and hyphens in the wrong place are not.
bool isCanonicalUuidText(List<int> text, int start, int end) {
  if (end - start != uuidTextLength) {
    return false;
  }
  for (var i = 0; i < uuidTextLength; i++) {
    final character = text[start + i];
    if (_isHyphen(i) ? character != 0x2d : _lowerHexValue(character) < 0) {
      return false;
    }
  }
  return true;
}

/// The 128 bits of [value] as a pair of 64-bit `int` patterns, the first 8 bytes and the last 8 bytes
/// in RFC 9562 order, or null when the text it holds is no uuid.
///
/// A `UuidValue` holds a string that `UuidValue.raw` takes without a check, so the writer derives the
/// 16 bytes from the text and writes the canonical lowercase form from them, whatever the case the
/// value was built with. Text that is not 8, 4, 4, 4 and 12 hex digits joined by `-` (braces, no
/// hyphens, a prefix, a wrong length) is no uuid and is refused, never repaired.
(int, int)? uuidBitsOf(UuidValue value) {
  final text = value.uuid.codeUnits;
  if (text.length != uuidTextLength) {
    return null;
  }
  var hi = 0;
  var lo = 0;
  var digits = 0;
  for (var i = 0; i < uuidTextLength; i++) {
    final character = text[i];
    if (_isHyphen(i)) {
      if (character != 0x2d) {
        return null;
      }
      continue;
    }
    final digit = _anyHexValue(character);
    if (digit < 0) {
      return null;
    }
    if (digits < 16) {
      hi = (hi << 4) | digit;
    } else {
      lo = (lo << 4) | digit;
    }
    digits++;
  }
  return (hi, lo);
}
