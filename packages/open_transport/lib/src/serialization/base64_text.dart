// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Standard base64 (RFC 4648 section 4) in its one canonical form for the `bytes` kind on JSON: the
/// padded alphabet `A-Za-z0-9+/`, a multiple of 4 characters, nothing else in the text and the
/// unused bits of the last character zero (OT-WIRE-403).
library;

import 'dart:typed_data';

const String _alphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/// The number of characters of the base64 text of [byteCount] bytes.
int base64TextLength(int byteCount) => (byteCount + 2) ~/ 3 * 4;

/// Writes the base64 text of [bytes] into [target] at [offset], which the caller has made room for
/// ([base64TextLength]); returns the offset after the last character.
int base64EncodeInto(Uint8List bytes, Uint8List target, int offset) {
  var at = offset;
  var i = 0;
  for (; i + 2 < bytes.length; i += 3) {
    final group = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
    target[at++] = _alphabet.codeUnitAt(group >> 18);
    target[at++] = _alphabet.codeUnitAt((group >> 12) & 0x3f);
    target[at++] = _alphabet.codeUnitAt((group >> 6) & 0x3f);
    target[at++] = _alphabet.codeUnitAt(group & 0x3f);
  }
  final left = bytes.length - i;
  if (left == 1) {
    final group = bytes[i] << 16;
    target[at++] = _alphabet.codeUnitAt(group >> 18);
    target[at++] = _alphabet.codeUnitAt((group >> 12) & 0x3f);
    target[at++] = 0x3d;
    target[at++] = 0x3d;
  } else if (left == 2) {
    final group = (bytes[i] << 16) | (bytes[i + 1] << 8);
    target[at++] = _alphabet.codeUnitAt(group >> 18);
    target[at++] = _alphabet.codeUnitAt((group >> 12) & 0x3f);
    target[at++] = _alphabet.codeUnitAt((group >> 6) & 0x3f);
    target[at++] = 0x3d;
  }
  return at;
}

int _value(int character) {
  if (character >= 0x41 && character <= 0x5a) {
    return character - 0x41;
  }
  if (character >= 0x61 && character <= 0x7a) {
    return character - 0x61 + 26;
  }
  if (character >= 0x30 && character <= 0x39) {
    return character - 0x30 + 52;
  }
  if (character == 0x2b) {
    return 62;
  }
  return character == 0x2f ? 63 : -1;
}

/// The bytes of the canonical base64 text from [start] to [end], or null when the text is in any
/// other form: unpadded, another alphabet, whitespace, padding anywhere but the end, or non-zero
/// unused bits (`QR==`).
Uint8List? base64DecodeStrict(Uint8List text, int start, int end) {
  final length = end - start;
  if (length % 4 != 0) {
    return null;
  }
  if (length == 0) {
    return Uint8List(0);
  }
  var padding = 0;
  if (text[end - 1] == 0x3d) {
    padding = text[end - 2] == 0x3d ? 2 : 1;
  }
  final decoded = Uint8List(length ~/ 4 * 3 - padding);
  var at = 0;
  for (var i = start; i < end; i += 4) {
    final last = i + 4 == end;
    final a = _value(text[i]);
    final b = _value(text[i + 1]);
    var c = 0;
    var d = 0;
    var bytes = 3;
    if (last && padding == 2) {
      if (text[i + 2] != 0x3d || text[i + 3] != 0x3d || (b & 0xf) != 0) {
        return null;
      }
      bytes = 1;
    } else {
      c = _value(text[i + 2]);
      if (last && padding == 1) {
        if (text[i + 3] != 0x3d || (c & 0x3) != 0) {
          return null;
        }
        bytes = 2;
      } else {
        d = _value(text[i + 3]);
      }
    }
    if ((a | b | c | d) < 0) {
      return null;
    }
    final group = (a << 18) | (b << 12) | (c << 6) | d;
    decoded[at++] = group >> 16;
    if (bytes > 1) {
      decoded[at++] = (group >> 8) & 0xff;
    }
    if (bytes > 2) {
      decoded[at++] = group & 0xff;
    }
  }
  return decoded;
}
