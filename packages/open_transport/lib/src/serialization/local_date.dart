// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'civil_calendar.dart';
import 'text_digits.dart';
import 'utf8_text.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// A calendar date without a time or an offset: the `date` slot kind.
///
/// Year 0001 to 9999 and a day that exists in the proleptic Gregorian calendar. On both wires it is
/// the text `yyyy-MM-dd` (a MessagePack `str` or a JSON string, OT-WIRE-412); every other spelling is
/// refused. The type does not use a `DateTime`; the extensions of `dart_date_time_adapter.dart` (`DateTimeToWire`,
/// `OffsetDateTimeToDart`, `LocalDateToDart`) are the one named place that converts.
final class LocalDate implements Comparable<LocalDate> {
  /// The date of year [year] (1 to 9999), [month] (1 to 12) and [day]; throws a [WireException]
  /// (`range`) for a date that does not exist or lies outside years 1 to 9999.
  factory LocalDate(int year, int month, int day) {
    if (year < 1 ||
        year > 9999 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > daysInMonth(year, month)) {
      throw WireException(
        WireReason.range,
        'no date of the years 1 to 9999 has the year $year, the month $month and the day $day',
      );
    }
    return LocalDate._(year, month, day);
  }

  const LocalDate._(this.year, this.month, this.day);

  /// The date [days] days after 1970-01-01 (before it when negative); throws a [WireException]
  /// (`range`) outside years 1 to 9999.
  factory LocalDate.fromEpochDays(int days) {
    if (days < _minEpochDays || days > _maxEpochDays) {
      throw WireException(
        WireReason.range,
        'the day $days from 1970-01-01 is outside years 1 to 9999',
      );
    }
    final civil = civilFromDays(days);
    return LocalDate._(civil.year, civil.month, civil.day);
  }

  /// Reads the canonical text `yyyy-MM-dd` and refuses every other spelling with a
  /// [WireException] (`non-canonical-text`).
  factory LocalDate.parse(String text) {
    final bytes = canonicalTextBytes(text);
    final value = parseDateText(bytes, 0, bytes.length);
    if (value == null) {
      throw WireException(
        WireReason.nonCanonicalText,
        'not a canonical date text: $text',
      );
    }
    return value;
  }

  /// 0001-01-01, the smallest date.
  static const LocalDate minValue = LocalDate._(1, 1, 1);

  /// 9999-12-31, the largest date.
  static const LocalDate maxValue = LocalDate._(9999, 12, 31);

  /// The year, 1 to 9999.
  final int year;

  /// The month, 1 to 12.
  final int month;

  /// The day of the month, 1 to 31.
  final int day;

  /// The number of days from 1970-01-01 to this date, negative before it.
  int get epochDays => daysFromCivil(year, month, day);

  /// Orders by year, then month, then day.
  @override
  int compareTo(LocalDate other) => epochDays.compareTo(other.epochDays);

  @override
  bool operator ==(Object other) =>
      other is LocalDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  /// The canonical text `yyyy-MM-dd`.
  @override
  String toString() {
    final text = Uint8List(dateTextLength);
    formatDateInto(this, text, 0);
    return String.fromCharCodes(text);
  }
}

const int _minEpochDays = -719162;
const int _maxEpochDays = 2932896;

/// The length of a date text, `yyyy-MM-dd`, in bytes.
const int dateTextLength = 10;

/// Writes the text of [value] into [target] at [offset] ([dateTextLength] bytes).
void formatDateInto(LocalDate value, Uint8List target, int offset) {
  writeTwoDigits(target, offset, value.year ~/ 100);
  writeTwoDigits(target, offset + 2, value.year % 100);
  target[offset + 4] = 0x2d;
  writeTwoDigits(target, offset + 5, value.month);
  target[offset + 7] = 0x2d;
  writeTwoDigits(target, offset + 8, value.day);
}

/// The date of the exact bytes of its text from [start] to [end], or null for any other spelling:
/// another length, a time part, an offset, year 0000, a day that does not exist.
LocalDate? parseDateText(Uint8List text, int start, int end) {
  if (end - start != dateTextLength) {
    return null;
  }
  final century = twoDigits(text, start);
  final yearOfCentury = twoDigits(text, start + 2);
  final month = twoDigits(text, start + 5);
  final day = twoDigits(text, start + 8);
  if (century < 0 ||
      yearOfCentury < 0 ||
      text[start + 4] != 0x2d ||
      text[start + 7] != 0x2d) {
    return null;
  }
  final year = century * 100 + yearOfCentury;
  if (year < 1 ||
      month < 1 ||
      month > 12 ||
      day < 1 ||
      day > daysInMonth(year, month)) {
    return null;
  }
  return LocalDate._(year, month, day);
}
