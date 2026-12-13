// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The proleptic Gregorian calendar in integer arithmetic (days from and to a civil date), so that
/// the date and time kinds need no `DateTime`. The algorithm is Howard Hinnant's `days_from_civil`
/// and `civil_from_days`; the tests check every day of years 1 to 9999 against `DateTime.utc`.
library;

/// Microseconds in a day.
const int microsecondsPerDay = 86400000000;

/// Microseconds in a minute.
const int microsecondsPerMinute = 60000000;

/// Whether [year] is a leap year of the proleptic Gregorian calendar.
bool isLeapYear(int year) =>
    year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

/// The number of days of [month] (1 to 12) in [year].
int daysInMonth(int year, int month) {
  switch (month) {
    case 2:
      return isLeapYear(year) ? 29 : 28;
    case 4:
    case 6:
    case 9:
    case 11:
      return 30;
    default:
      return 31;
  }
}

/// The number of days from 1970-01-01 to the civil date, negative before it.
int daysFromCivil(int year, int month, int day) {
  final y = month <= 2 ? year - 1 : year;
  final era = (y >= 0 ? y : y - 399) ~/ 400;
  final yearOfEra = y - era * 400;
  final dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + day - 1;
  final dayOfEra =
      yearOfEra * 365 + yearOfEra ~/ 4 - yearOfEra ~/ 100 + dayOfYear;
  return era * 146097 + dayOfEra - 719468;
}

/// The civil date of the day [days] from 1970-01-01.
({int year, int month, int day}) civilFromDays(int days) {
  final z = days + 719468;
  final era = (z >= 0 ? z : z - 146096) ~/ 146097;
  final dayOfEra = z - era * 146097;
  final yearOfEra =
      (dayOfEra - dayOfEra ~/ 1460 + dayOfEra ~/ 36524 - dayOfEra ~/ 146096) ~/
      365;
  final dayOfYear =
      dayOfEra - (365 * yearOfEra + yearOfEra ~/ 4 - yearOfEra ~/ 100);
  final monthPart = (5 * dayOfYear + 2) ~/ 153;
  final day = dayOfYear - (153 * monthPart + 2) ~/ 5 + 1;
  final month = monthPart < 10 ? monthPart + 3 : monthPart - 9;
  return (
    year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0),
    month: month,
    day: day,
  );
}
