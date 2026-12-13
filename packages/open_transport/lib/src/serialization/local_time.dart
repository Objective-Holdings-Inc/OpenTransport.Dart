// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'text_digits.dart';
import 'utf8_text.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// A time of day without a date or an offset: the `time` slot kind.
///
/// From `00:00:00.000000` to `23:59:59.999999`, in whole microseconds. On both wires it is the text
/// `HH:mm:ss.ffffff` (OT-WIRE-413); every other spelling is refused. A finer value does not exist as
/// a [LocalTime]: [LocalTime.fromNanosecondOfDay] refuses it (`sub-microsecond`, OT-WIRE-415), and
/// nothing rounds or truncates.
final class LocalTime implements Comparable<LocalTime> {
  /// The time of [hour] (0 to 23), [minute] (0 to 59), [second] (0 to 59) and [microsecond]
  /// (0 to 999999); throws a [WireException] (`range`) for another field.
  factory LocalTime(int hour, int minute, int second, [int microsecond = 0]) {
    if (hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        second < 0 ||
        second > 59 ||
        microsecond < 0 ||
        microsecond > 999999) {
      throw WireException(
        WireReason.range,
        'no time of day has the hour $hour, the minute $minute, the second $second and the microsecond $microsecond',
      );
    }
    return LocalTime._(
      ((hour * 60 + minute) * 60 + second) * 1000000 + microsecond,
    );
  }

  const LocalTime._(this.microsecondOfDay);

  /// The time [microseconds] after midnight; throws a [WireException] (`range`) unless it is 0 to
  /// 86399999999.
  factory LocalTime.fromMicrosecondOfDay(int microseconds) {
    if (microseconds < 0 || microseconds >= _microsecondsPerDay) {
      throw WireException(
        WireReason.range,
        '$microseconds us is not a time of day',
      );
    }
    return LocalTime._(microseconds);
  }

  /// The time [nanoseconds] after midnight; throws a [WireException]: `sub-microsecond` when it is
  /// not a whole number of microseconds, `range` when it is not within one day.
  factory LocalTime.fromNanosecondOfDay(BigInt nanoseconds) {
    if (nanoseconds.remainder(BigInt.from(1000)) != BigInt.zero) {
      throw WireException(
        WireReason.subMicrosecond,
        '$nanoseconds ns is not a whole number of microseconds',
      );
    }
    final microseconds = nanoseconds ~/ BigInt.from(1000);
    if (microseconds.isNegative ||
        microseconds >= BigInt.from(_microsecondsPerDay)) {
      throw WireException(
        WireReason.range,
        '$nanoseconds ns is not a time of day',
      );
    }
    return LocalTime._(microseconds.toInt());
  }

  /// Reads the canonical text `HH:mm:ss.ffffff` and refuses every other spelling with a
  /// [WireException] (`non-canonical-text`).
  factory LocalTime.parse(String text) {
    final bytes = canonicalTextBytes(text);
    final value = parseTimeText(bytes, 0, bytes.length);
    if (value == null) {
      throw WireException(
        WireReason.nonCanonicalText,
        'not a canonical time text: $text',
      );
    }
    return value;
  }

  /// 00:00:00.000000.
  static const LocalTime midnight = LocalTime._(0);

  /// The microseconds since midnight, 0 to 86399999999.
  final int microsecondOfDay;

  /// The hour, 0 to 23.
  int get hour => microsecondOfDay ~/ 3600000000;

  /// The minute, 0 to 59.
  int get minute => microsecondOfDay ~/ 60000000 % 60;

  /// The second, 0 to 59.
  int get second => microsecondOfDay ~/ 1000000 % 60;

  /// The microsecond of the second, 0 to 999999.
  int get microsecond => microsecondOfDay % 1000000;

  /// Orders by the time of day.
  @override
  int compareTo(LocalTime other) =>
      microsecondOfDay.compareTo(other.microsecondOfDay);

  @override
  bool operator ==(Object other) =>
      other is LocalTime && other.microsecondOfDay == microsecondOfDay;

  @override
  int get hashCode => microsecondOfDay.hashCode;

  /// The canonical text `HH:mm:ss.ffffff`.
  @override
  String toString() {
    final text = Uint8List(timeTextLength);
    formatTimeInto(this, text, 0);
    return String.fromCharCodes(text);
  }
}

const int _microsecondsPerDay = 86400000000;

/// The length of a time text, `HH:mm:ss.ffffff`, in bytes.
const int timeTextLength = 15;

/// Writes the text of [value] into [target] at [offset] ([timeTextLength] bytes).
void formatTimeInto(LocalTime value, Uint8List target, int offset) {
  writeTwoDigits(target, offset, value.hour);
  target[offset + 2] = 0x3a;
  writeTwoDigits(target, offset + 3, value.minute);
  target[offset + 5] = 0x3a;
  writeTwoDigits(target, offset + 6, value.second);
  target[offset + 8] = 0x2e;
  var micros = value.microsecond;
  for (var i = timeTextLength - 1; i >= 9; i--) {
    target[offset + i] = 0x30 + micros % 10;
    micros ~/= 10;
  }
}

/// The time of the exact bytes of its text from [start] to [end], or null for any other spelling:
/// another length, an offset, fewer or more than 6 fraction digits, hour 24, second 60.
LocalTime? parseTimeText(Uint8List text, int start, int end) {
  if (end - start != timeTextLength) {
    return null;
  }
  final hour = twoDigits(text, start);
  final minute = twoDigits(text, start + 3);
  final second = twoDigits(text, start + 6);
  if (hour < 0 ||
      hour > 23 ||
      minute < 0 ||
      minute > 59 ||
      second < 0 ||
      second > 59 ||
      text[start + 2] != 0x3a ||
      text[start + 5] != 0x3a ||
      text[start + 8] != 0x2e) {
    return null;
  }
  var micros = 0;
  for (var i = 9; i < timeTextLength; i++) {
    final digit = text[start + i] - 0x30;
    if (digit < 0 || digit > 9) {
      return null;
    }
    micros = micros * 10 + digit;
  }
  return LocalTime._(((hour * 60 + minute) * 60 + second) * 1000000 + micros);
}
