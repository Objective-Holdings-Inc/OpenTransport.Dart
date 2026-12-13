// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'exact_integers.dart';
import 'local_date.dart';
import 'offset_date_time.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// The one named place where a wire date or time meets the Dart `DateTime`.
///
/// The wire types never hold or use a `DateTime`; an application that has one converts here, and the
/// conversion says what it keeps. A `DateTime` holds whole microseconds (the VM and dart2wasm), so it
/// can never carry a finer part.
extension DateTimeToWire on DateTime {
  /// The instant of this `DateTime` as an [OffsetDateTime]: a UTC value gets the offset 0 (written
  /// `Z`), a local value keeps the offset of its time zone at that instant. Throws a
  /// [WireException] (`range`) when the instant is outside years 1 to 9999 or the time zone's offset
  /// is not a whole number of minutes within 14 hours.
  OffsetDateTime toWireDateTime() {
    ensureExactIntegers();
    final offset = isUtc ? Duration.zero : timeZoneOffset;
    if (offset.inMicroseconds % Duration.microsecondsPerMinute != 0) {
      throw WireException(
        WireReason.range,
        'the offset $offset is not a whole number of minutes',
      );
    }
    return OffsetDateTime.fromEpochMicroseconds(
      microsecondsSinceEpoch,
      offset.inMinutes,
    );
  }

  /// The calendar date of this `DateTime` as it reads (in UTC for a UTC value, in the local time zone
  /// otherwise); throws a [WireException] (`range`) outside years 1 to 9999.
  LocalDate toWireDate() => LocalDate(year, month, day);
}

/// Conversions from the wire types to a Dart `DateTime`.
extension OffsetDateTimeToDart on OffsetDateTime {
  /// The instant as a UTC `DateTime`; the offset it was written in is not kept (use
  /// [OffsetDateTime.offsetMinutes] to keep it).
  DateTime toDartDateTimeUtc() =>
      DateTime.fromMicrosecondsSinceEpoch(utcEpochMicroseconds, isUtc: true);
}

/// Conversions from a wire date to a Dart `DateTime`.
extension LocalDateToDart on LocalDate {
  /// Midnight UTC of this date as a `DateTime`.
  DateTime toDartDateTimeUtc() => DateTime.utc(year, month, day);
}
