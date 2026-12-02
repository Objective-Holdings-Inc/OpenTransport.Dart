import 'package:uuid/uuid_value.dart';

import '../serialization/local_date.dart';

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
