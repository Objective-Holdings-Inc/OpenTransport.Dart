// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'civil_calendar.dart';
import 'exact_integers.dart';
import 'local_date.dart';
import 'local_time.dart';
import 'text_digits.dart';
import 'utf8_text.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// The largest offset magnitude, 14 hours, in minutes.
const int _maxOffsetMinutes = 840;

/// The smallest instant, 0001-01-01T00:00:00.000000Z, in microseconds since 1970-01-01T00:00:00Z.
const int _minMicroseconds = -719162 * microsecondsPerDay;

/// The largest instant, 9999-12-31T23:59:59.999999Z, in microseconds since 1970-01-01T00:00:00Z.
const int _maxMicroseconds = (2932896 + 1) * microsecondsPerDay - 1;

/// An instant with the offset it was written in: the `datetime` slot kind.
///
/// Held as whole microseconds since 1970-01-01T00:00:00Z (the UTC instant) and the offset in minutes,
/// from -840 to 840. Both the local year and the year of the UTC instant lie in 1 to 9999
/// (OT-WIRE-411). The text is strict RFC 3339 on both wires, `yyyy-MM-ddTHH:mm:ss.ffffff` with
/// exactly six fraction digits and then `Z` for a zero offset or `+hh:mm` / `-hh:mm` (OT-WIRE-410);
/// every other spelling is refused. A value finer than a microsecond does not exist as an
/// [OffsetDateTime]: [OffsetDateTime.fromEpochNanoseconds] refuses it (`sub-microsecond`,
/// OT-WIRE-415), and nothing rounds or truncates.
///
/// `==`, [hashCode] and [compareTo] are by the instant, as `DateTimeOffset` in C#: the same instant
/// in two offsets is equal. [sameDatum] also compares the offset, which a round trip must keep. The
/// type does not use a `DateTime`; the extensions of `dart_date_time_adapter.dart`
/// (`DateTimeToWire`, `OffsetDateTimeToDart`, `LocalDateToDart`) are the one named place that converts.
final class OffsetDateTime implements Comparable<OffsetDateTime> {
  const OffsetDateTime._(this.utcEpochMicroseconds, this.offsetMinutes);

  /// The instant [utcEpochMicroseconds] after 1970-01-01T00:00:00Z, written in an offset of
  /// [offsetMinutes] (-840 to 840) from UTC; throws a [WireException] (`range`) for an offset
  /// beyond 14 hours or an instant (or its local reading) outside years 1 to 9999.
  factory OffsetDateTime.fromEpochMicroseconds(
    int utcEpochMicroseconds,
    int offsetMinutes,
  ) {
    ensureExactIntegers();
    if (!_inRange(utcEpochMicroseconds, offsetMinutes)) {
      throw WireException(
        WireReason.range,
        'the instant $utcEpochMicroseconds us with an offset of $offsetMinutes min is outside years 1 to 9999 or the offset is beyond 14 hours',
      );
    }
    return OffsetDateTime._(utcEpochMicroseconds, offsetMinutes);
  }

  /// The instant [utcEpochNanoseconds] after 1970-01-01T00:00:00Z, written in an offset of
  /// [offsetMinutes]; throws a [WireException]: `sub-microsecond` when it is not a whole number of
  /// microseconds, `range` as [OffsetDateTime.fromEpochMicroseconds].
  factory OffsetDateTime.fromEpochNanoseconds(
    BigInt utcEpochNanoseconds,
    int offsetMinutes,
  ) {
    if (utcEpochNanoseconds.remainder(BigInt.from(1000)) != BigInt.zero) {
      throw WireException(
        WireReason.subMicrosecond,
        '$utcEpochNanoseconds ns is not a whole number of microseconds',
      );
    }
    final microseconds = utcEpochNanoseconds ~/ BigInt.from(1000);
    if (!microseconds.isValidInt) {
      throw WireException(
        WireReason.range,
        '$utcEpochNanoseconds ns is outside years 1 to 9999',
      );
    }
    return OffsetDateTime.fromEpochMicroseconds(
      microseconds.toInt(),
      offsetMinutes,
    );
  }

  /// The instant that reads [date] and [time] in an offset of [offsetMinutes] (-840 to 840); throws
  /// a [WireException] (`range`) when the UTC instant is outside years 1 to 9999 or the offset is
  /// beyond 14 hours.
  factory OffsetDateTime.fromLocal(
    LocalDate date,
    LocalTime time,
    int offsetMinutes,
  ) => OffsetDateTime.fromEpochMicroseconds(
    date.epochDays * microsecondsPerDay +
        time.microsecondOfDay -
        offsetMinutes * microsecondsPerMinute,
    offsetMinutes,
  );

  /// Reads the canonical text and refuses every other spelling with a [WireException]:
  /// `non-canonical-text`, or `range` when the UTC instant is outside years 1 to 9999.
  factory OffsetDateTime.parse(String text) {
    final bytes = canonicalTextBytes(text);
    final result = parseDateTimeText(bytes, 0, bytes.length);
    final value = result.value;
    if (value == null) {
      throw WireException(
        result.reason,
        'not a canonical datetime text: $text',
      );
    }
    return value;
  }

  /// The microseconds from 1970-01-01T00:00:00Z to the instant, negative before it.
  final int utcEpochMicroseconds;

  /// The offset from UTC the value is written in, in minutes (-840 to 840).
  final int offsetMinutes;

  int get _localMicroseconds =>
      utcEpochMicroseconds + offsetMinutes * microsecondsPerMinute;

  /// The local date, the date part of the text.
  LocalDate get localDate => LocalDate.fromEpochDays(
    (_localMicroseconds - _localMicroseconds % microsecondsPerDay) ~/
        microsecondsPerDay,
  );

  /// The local time of day, the time part of the text.
  LocalTime get localTime =>
      LocalTime.fromMicrosecondOfDay(_localMicroseconds % microsecondsPerDay);

  /// Whether [other] is the very same datum: the same instant in the same offset.
  bool sameDatum(OffsetDateTime other) =>
      other.utcEpochMicroseconds == utcEpochMicroseconds &&
      other.offsetMinutes == offsetMinutes;

  /// Orders by the instant; two offsets of one instant compare equal.
  @override
  int compareTo(OffsetDateTime other) =>
      utcEpochMicroseconds.compareTo(other.utcEpochMicroseconds);

  /// Equal when the instant is equal, whatever the offset (see [sameDatum]).
  @override
  bool operator ==(Object other) =>
      other is OffsetDateTime &&
      other.utcEpochMicroseconds == utcEpochMicroseconds;

  @override
  int get hashCode => utcEpochMicroseconds.hashCode;

  /// The canonical text.
  @override
  String toString() {
    final text = Uint8List(dateTimeOffsetTextLength);
    final length = formatDateTimeInto(this, text, 0);
    return String.fromCharCodes(text, 0, length);
  }
}

bool _inRange(int utcMicroseconds, int offsetMinutes) {
  if (offsetMinutes < -_maxOffsetMinutes || offsetMinutes > _maxOffsetMinutes) {
    return false;
  }
  final local = utcMicroseconds + offsetMinutes * microsecondsPerMinute;
  return utcMicroseconds >= _minMicroseconds &&
      utcMicroseconds <= _maxMicroseconds &&
      local >= _minMicroseconds &&
      local <= _maxMicroseconds;
}

/// The length of a datetime text with `Z`, in bytes.
const int dateTimeUtcTextLength = 27;

/// The length of a datetime text with a numeric offset, in bytes.
const int dateTimeOffsetTextLength = 32;

/// Writes the text of [value] into [target] at [offset] and returns its length: 27 bytes with `Z`,
/// 32 with a numeric offset.
int formatDateTimeInto(OffsetDateTime value, Uint8List target, int offset) {
  formatDateInto(value.localDate, target, offset);
  target[offset + dateTextLength] = 0x54;
  formatTimeInto(value.localTime, target, offset + dateTextLength + 1);
  final minutes = value.offsetMinutes;
  if (minutes == 0) {
    target[offset + dateTimeUtcTextLength - 1] = 0x5a;
    return dateTimeUtcTextLength;
  }
  final magnitude = minutes.abs();
  target[offset + dateTimeUtcTextLength - 1] = minutes < 0 ? 0x2d : 0x2b;
  writeTwoDigits(target, offset + dateTimeUtcTextLength, magnitude ~/ 60);
  target[offset + dateTimeUtcTextLength + 2] = 0x3a;
  writeTwoDigits(target, offset + dateTimeUtcTextLength + 3, magnitude % 60);
  return dateTimeOffsetTextLength;
}

/// The datetime of the exact bytes of its text from [start] to [end], or the reason it is refused:
/// `non-canonical-text` for any other spelling (a missing offset, `+00:00`, an offset beyond 14:00,
/// fewer or more than 6 fraction digits, a lowercase `t` or `z`, hour 24, second 60, a day that does
/// not exist), `range` when the UTC instant is outside years 1 to 9999 (OT-WIRE-411).
({OffsetDateTime? value, WireReason reason}) parseDateTimeText(
  Uint8List text,
  int start,
  int end,
) {
  const refused = (value: null, reason: WireReason.nonCanonicalText);
  final length = end - start;
  if (length != dateTimeUtcTextLength && length != dateTimeOffsetTextLength) {
    return refused;
  }
  final date = parseDateText(text, start, start + dateTextLength);
  final time = parseTimeText(
    text,
    start + dateTextLength + 1,
    start + dateTimeUtcTextLength - 1,
  );
  if (date == null || time == null || text[start + dateTextLength] != 0x54) {
    return refused;
  }
  var offsetMinutes = 0;
  final marker = text[start + dateTimeUtcTextLength - 1];
  if (length == dateTimeUtcTextLength) {
    if (marker != 0x5a) {
      return refused;
    }
  } else {
    final hours = twoDigits(text, start + dateTimeUtcTextLength);
    final minutes = twoDigits(text, start + dateTimeUtcTextLength + 3);
    if ((marker != 0x2b && marker != 0x2d) ||
        text[start + dateTimeUtcTextLength + 2] != 0x3a ||
        hours < 0 ||
        hours > 14 ||
        minutes < 0 ||
        minutes > 59 ||
        (hours == 14 && minutes != 0) ||
        (hours == 0 && minutes == 0)) {
      return refused;
    }
    offsetMinutes = (hours * 60 + minutes) * (marker == 0x2d ? -1 : 1);
  }
  final utc =
      date.epochDays * microsecondsPerDay +
      time.microsecondOfDay -
      offsetMinutes * microsecondsPerMinute;
  if (utc < _minMicroseconds || utc > _maxMicroseconds) {
    return (value: null, reason: WireReason.range);
  }
  return (value: OffsetDateTime._(utc, offsetMinutes), reason: WireReason.none);
}
