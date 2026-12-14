// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Strict UTF-8 (RFC 3629) for the string kinds, written out so that the same rules hold on the VM
/// and on dart2wasm and so that no decoder with a replacement character is on the wire path: no
/// overlong sequence, no encoded surrogate (U+D800 to U+DFFF), nothing above U+10FFFF, no truncated
/// sequence (OT-WIRE-014, OT-WIRE-024).
library;

import 'dart:typed_data';

import 'wire_exception.dart';
import 'wire_reason.dart';

/// The deepest nesting a value may have: every array, map, object, union and `json` container is one
/// level (OT-WIRE-600).
const int maxWireDepth = 64;

/// The length of the well-formed UTF-8 sequence that starts at [index] in [bytes] (which end at
/// [end]): 1 to 4; 0 when the bytes there are not well-formed; -1 when they are a well-formed
/// prefix that the end of the input cuts short.
int utf8SequenceLength(Uint8List bytes, int index, int end) {
  final first = bytes[index];
  if (first < 0x80) {
    return 1;
  }
  if (first < 0xc2) {
    // A continuation byte, or the overlong leads 0xc0 and 0xc1.
    return 0;
  }
  if (first < 0xe0) {
    if (index + 1 >= end) {
      return -1;
    }
    return (bytes[index + 1] & 0xc0) == 0x80 ? 2 : 0;
  }
  if (first < 0xf0) {
    if (index + 1 >= end) {
      return -1;
    }
    final second = bytes[index + 1];
    final low = first == 0xe0 ? 0xa0 : 0x80;
    final high = first == 0xed ? 0x9f : 0xbf;
    if (second < low || second > high) {
      return 0;
    }
    if (index + 2 >= end) {
      return -1;
    }
    return (bytes[index + 2] & 0xc0) == 0x80 ? 3 : 0;
  }
  if (first < 0xf5) {
    if (index + 1 >= end) {
      return -1;
    }
    final second = bytes[index + 1];
    final low = first == 0xf0 ? 0x90 : 0x80;
    final high = first == 0xf4 ? 0x8f : 0xbf;
    if (second < low || second > high) {
      return 0;
    }
    if (index + 2 >= end) {
      return -1;
    }
    if ((bytes[index + 2] & 0xc0) != 0x80) {
      return 0;
    }
    if (index + 3 >= end) {
      return -1;
    }
    return (bytes[index + 3] & 0xc0) == 0x80 ? 4 : 0;
  }
  return 0;
}

/// Whether the bytes from [start] to [end] are well-formed UTF-8.
bool isWellFormedUtf8(Uint8List bytes, int start, int end) {
  var i = start;
  while (i < end) {
    if (bytes[i] < 0x80) {
      i++;
      continue;
    }
    final length = utf8SequenceLength(bytes, i, end);
    if (length <= 0) {
      return false;
    }
    i += length;
  }
  return true;
}

/// The string of the well-formed UTF-8 bytes from [start] to [end]. The caller has checked them
/// (see [isWellFormedUtf8]); the result is undefined for other bytes.
String decodeUtf8(Uint8List bytes, int start, int end) {
  var i = start;
  while (i < end && bytes[i] < 0x80) {
    i++;
  }
  if (i == end) {
    return String.fromCharCodes(bytes, start, end);
  }
  // Every UTF-8 sequence needs at least as many bytes as the UTF-16 units it becomes.
  final units = Uint16List(end - start);
  var count = 0;
  for (var j = start; j < i; j++) {
    units[count++] = bytes[j];
  }
  while (i < end) {
    final first = bytes[i];
    if (first < 0x80) {
      units[count++] = first;
      i++;
    } else if (first < 0xe0) {
      units[count++] = ((first & 0x1f) << 6) | (bytes[i + 1] & 0x3f);
      i += 2;
    } else if (first < 0xf0) {
      units[count++] =
          ((first & 0x0f) << 12) |
          ((bytes[i + 1] & 0x3f) << 6) |
          (bytes[i + 2] & 0x3f);
      i += 3;
    } else {
      final scalar =
          (((first & 0x07) << 18) |
              ((bytes[i + 1] & 0x3f) << 12) |
              ((bytes[i + 2] & 0x3f) << 6) |
              (bytes[i + 3] & 0x3f)) -
          0x10000;
      units[count++] = 0xd800 | (scalar >> 10);
      units[count++] = 0xdc00 | (scalar & 0x3ff);
      i += 4;
    }
  }
  return String.fromCharCodes(units, 0, count);
}

/// The number of UTF-8 bytes of [value], or -1 when it holds an unpaired surrogate, which no writer
/// may replace (OT-WIRE-024).
int utf8LengthOf(String value) {
  var length = 0;
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit < 0x80) {
      length++;
    } else if (unit < 0x800) {
      length += 2;
    } else if (unit >= 0xd800 && unit <= 0xdfff) {
      if (unit > 0xdbff ||
          i + 1 == value.length ||
          (value.codeUnitAt(i + 1) & 0xfc00) != 0xdc00) {
        return -1;
      }
      length += 4;
      i++;
    } else {
      length += 3;
    }
  }
  return length;
}

/// Writes [value] as UTF-8 into [target] at [offset]. The caller has measured it with
/// [utf8LengthOf] and made room; returns the offset after the last byte.
int encodeUtf8Into(String value, Uint8List target, int offset) {
  var at = offset;
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit < 0x80) {
      target[at++] = unit;
    } else if (unit < 0x800) {
      target[at++] = 0xc0 | (unit >> 6);
      target[at++] = 0x80 | (unit & 0x3f);
    } else if (unit >= 0xd800 && unit <= 0xdbff) {
      final scalar =
          0x10000 + ((unit & 0x3ff) << 10) + (value.codeUnitAt(++i) & 0x3ff);
      target[at++] = 0xf0 | (scalar >> 18);
      target[at++] = 0x80 | ((scalar >> 12) & 0x3f);
      target[at++] = 0x80 | ((scalar >> 6) & 0x3f);
      target[at++] = 0x80 | (scalar & 0x3f);
    } else {
      target[at++] = 0xe0 | (unit >> 12);
      target[at++] = 0x80 | ((unit >> 6) & 0x3f);
      target[at++] = 0x80 | (unit & 0x3f);
    }
  }
  return at;
}

/// The UTF-8 bytes of [text], for the strict `parse` factories of the text kinds: a string with an
/// unpaired surrogate is refused with a [WireException] (`non-canonical-text`), and any other
/// non-ASCII character becomes bytes that no canonical text holds.
Uint8List canonicalTextBytes(String text) {
  final length = utf8LengthOf(text);
  if (length < 0) {
    throw const WireException(
      WireReason.nonCanonicalText,
      'not a canonical text: it holds an unpaired surrogate',
    );
  }
  final bytes = Uint8List(length);
  encodeUtf8Into(text, bytes, 0);
  return bytes;
}
