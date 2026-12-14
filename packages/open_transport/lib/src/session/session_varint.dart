// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'frame_reason.dart';

/// A QUIC variable-length integer (RFC 9000 section 16) in its shortest form (OT-SES-100).
///
/// A longer form is [FrameReason.nonShortest]; an input that ends inside the encoding is
/// [FrameReason.underRead].
abstract final class SessionVarint {
  /// The largest value a QUIC varint holds (2^62 - 1).
  static const int maxValue = (1 << 62) - 1;

  /// The number of bytes of the shortest encoding of [value].
  ///
  /// Values above [maxValue] still report 8.
  static int size(int value) {
    if (value < 64) {
      return 1;
    }
    if (value < 16384) {
      return 2;
    }
    return value < 1073741824 ? 4 : 8;
  }

  /// Writes [value] in its shortest form into [output].
  ///
  /// Throws a [RangeError] when [value] is negative or greater than [maxValue].
  static void write(BytesBuilder output, int value) {
    RangeError.checkValueInInterval(value, 0, maxValue, 'value');
    if (value < 64) {
      output.addByte(value);
      return;
    }
    if (value < 16384) {
      output
        ..addByte(0x40 | (value >> 8))
        ..addByte(value & 0xff);
      return;
    }
    if (value < 1073741824) {
      output
        ..addByte(0x80 | ((value >> 24) & 0x3f))
        ..addByte((value >> 16) & 0xff)
        ..addByte((value >> 8) & 0xff)
        ..addByte(value & 0xff);
      return;
    }
    output
      ..addByte(0xc0 | ((value >> 56) & 0x3f))
      ..addByte((value >> 48) & 0xff)
      ..addByte((value >> 40) & 0xff)
      ..addByte((value >> 32) & 0xff)
      ..addByte((value >> 24) & 0xff)
      ..addByte((value >> 16) & 0xff)
      ..addByte((value >> 8) & 0xff)
      ..addByte(value & 0xff);
  }

  /// Reads one varint at [offset] of [input].
  static VarintRead tryRead(Uint8List input, int offset) {
    if (offset < 0 || offset >= input.length) {
      return const VarintRead.refuse(FrameReason.underRead);
    }
    final first = input[offset];
    final length = 1 << (first >> 6);
    if (offset > input.length - length) {
      return const VarintRead.refuse(FrameReason.underRead);
    }
    var decoded = first & 0x3f;
    for (var i = 1; i < length; i++) {
      decoded = (decoded << 8) | input[offset + i];
    }
    if (size(decoded) != length) {
      return const VarintRead.refuse(FrameReason.nonShortest);
    }
    return VarintRead.ok(decoded, offset + length);
  }
}

/// The outcome of [SessionVarint.tryRead].
final class VarintRead {
  /// A successful read of [value], with the next byte at [nextOffset].
  const VarintRead.ok(this.value, this.nextOffset) : reason = FrameReason.none;

  /// A refused read.
  const VarintRead.refuse(this.reason) : value = 0, nextOffset = 0;

  /// [FrameReason.none] on success, otherwise the first fault.
  final FrameReason reason;

  /// The integer when [reason] is [FrameReason.none].
  final int value;

  /// The offset after the encoding when [reason] is [FrameReason.none].
  final int nextOffset;
}
