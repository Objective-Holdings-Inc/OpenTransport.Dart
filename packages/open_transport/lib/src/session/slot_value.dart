// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:uuid/uuid_value.dart';

import '../serialization/int128.dart';
import '../serialization/local_date.dart';
import '../serialization/local_time.dart';
import '../serialization/offset_date_time.dart';
import '../serialization/uint128.dart';
import '../serialization/uint64.dart';

/// One parameter value of an `OPEN`, immutable.
sealed class SlotValue {
  const SlotValue();
}

/// A uuid.
final class UuidSlotValue extends SlotValue {
  /// Builds a uuid value.
  const UuidSlotValue(this.value);

  /// The uuid.
  final UuidValue value;
}

/// A null of a nullable slot.
final class NullSlotValue extends SlotValue {
  const NullSlotValue._();

  /// The single null value.
  static const NullSlotValue instance = NullSlotValue._();
}

/// An int32.
final class Int32SlotValue extends SlotValue {
  /// Builds an int32 value.
  const Int32SlotValue(this.value);

  /// The integer.
  final int value;
}

/// A date.
final class DateSlotValue extends SlotValue {
  /// Builds a date value.
  const DateSlotValue(this.value);

  /// The date.
  final LocalDate value;
}

/// A string.
final class StringSlotValue extends SlotValue {
  /// Builds a string value.
  const StringSlotValue(this.value);

  /// The string.
  final String value;
}

/// A boolean.
final class BooleanSlotValue extends SlotValue {
  /// Builds a boolean value.
  const BooleanSlotValue(this.value);

  /// The boolean.
  final bool value;
}

/// An int8.
final class Int8SlotValue extends SlotValue {
  /// Builds an int8 value.
  const Int8SlotValue(this.value);

  /// The integer.
  final int value;
}

/// An int16.
final class Int16SlotValue extends SlotValue {
  /// Builds an int16 value.
  const Int16SlotValue(this.value);

  /// The integer.
  final int value;
}

/// An int64.
final class Int64SlotValue extends SlotValue {
  /// Builds an int64 value.
  const Int64SlotValue(this.value);

  /// The integer.
  final int value;
}

/// An int128.
final class Int128SlotValue extends SlotValue {
  /// Builds an int128 value.
  const Int128SlotValue(this.value);

  /// The integer.
  final Int128 value;
}

/// A uint8.
final class Uint8SlotValue extends SlotValue {
  /// Builds a uint8 value.
  const Uint8SlotValue(this.value);

  /// The integer.
  final int value;
}

/// A uint16.
final class Uint16SlotValue extends SlotValue {
  /// Builds a uint16 value.
  const Uint16SlotValue(this.value);

  /// The integer.
  final int value;
}

/// A uint32.
final class Uint32SlotValue extends SlotValue {
  /// Builds a uint32 value.
  const Uint32SlotValue(this.value);

  /// The integer.
  final int value;
}

/// A uint64.
final class Uint64SlotValue extends SlotValue {
  /// Builds a uint64 value.
  const Uint64SlotValue(this.value);

  /// The integer.
  final Uint64 value;
}

/// A uint128.
final class Uint128SlotValue extends SlotValue {
  /// Builds a uint128 value.
  const Uint128SlotValue(this.value);

  /// The integer.
  final Uint128 value;
}

/// A time.
final class TimeSlotValue extends SlotValue {
  /// Builds a time value.
  const TimeSlotValue(this.value);

  /// The time.
  final LocalTime value;
}

/// A datetime.
final class DateTimeSlotValue extends SlotValue {
  /// Builds a datetime value.
  const DateTimeSlotValue(this.value);

  /// The datetime.
  final OffsetDateTime value;
}
