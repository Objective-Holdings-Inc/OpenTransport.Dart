// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'map_key_order.dart';
import 'wire_reason.dart';

/// Why a `json` tree has no wire form for the binary64 [value], or null when it has one (OT-WIRE-541,
/// OT-WIRE-542). The judgement is in the order of the rule: NaN and the infinities are `non-finite`, a
/// whole number within int64 (negative zero included) is `integral-double` because it is an integer
/// on the wire, and a whole number of magnitude 2^63 or more is `range` because its text would read
/// back as an integer outside int64. Both writers refuse with it and the MessagePack reader refuses
/// `integral-double` with it, so the rule is in one place.
WireReason? jsonNumberRefusal(double value) {
  if (!value.isFinite) {
    return WireReason.nonFinite;
  }
  if (value == value.truncateToDouble()) {
    // -2^63 is an int64; 2^63 is not.
    return value >= -9223372036854775808.0 && value < 9223372036854775808.0
        ? WireReason.integralDouble
        : WireReason.range;
  }
  return null;
}

/// A value of the `json` kind (OT-WIRE-540): a tree of null, boolean, integer, binary64 number, string,
/// array and string-keyed object. Every node is immutable, and `==` is by value.
///
/// An integer is a [JsonInteger] and a number a [JsonNumber]; the two are different values even when a
/// number is whole (`JsonNumber(1)` is not `JsonInteger(1)`), and a writer refuses a number whose value
/// is an integer within int64 (`integral-double`, OT-WIRE-541). The tree holds no `dynamic`, so a switch
/// over a [JsonValue] is exhaustive.
sealed class JsonValue {
  const JsonValue();
}

/// The null of a `json` tree.
final class JsonNull extends JsonValue {
  const JsonNull._();

  /// The one null.
  static const JsonNull instance = JsonNull._();

  @override
  String toString() => 'null';
}

/// A boolean of a `json` tree.
final class JsonBoolean extends JsonValue {
  /// Creates the boolean [value].
  const JsonBoolean(this.value);

  /// The boolean.
  final bool value;

  @override
  bool operator ==(Object other) =>
      other is JsonBoolean && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '$value';
}

/// An integer of a `json` tree: a whole number in the int64 range.
final class JsonInteger extends JsonValue {
  /// Creates the integer [value].
  const JsonInteger(this.value);

  /// The integer.
  final int value;

  @override
  bool operator ==(Object other) =>
      other is JsonInteger && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '$value';
}

/// A binary64 number of a `json` tree.
///
/// It may hold any `double`; the writer refuses what the wire has no text for: NaN and the infinities
/// (`non-finite`), a value that is an integer within int64, negative zero included (`integral-double`),
/// and a whole value of magnitude 2^63 or more (`range`, OT-WIRE-542).
/// `==` is by bits, so `-0.0` is not `0.0`.
final class JsonNumber extends JsonValue {
  /// Creates the number [value].
  const JsonNumber(this.value);

  /// The number.
  final double value;

  @override
  bool operator ==(Object other) =>
      other is JsonNumber && other.value.compareTo(value) == 0;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '$value';
}

/// A string of a `json` tree.
final class JsonString extends JsonValue {
  /// Creates the string [value].
  const JsonString(this.value);

  /// The string.
  final String value;

  @override
  bool operator ==(Object other) => other is JsonString && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '"$value"';
}

/// An array of a `json` tree.
final class JsonArray extends JsonValue {
  /// Creates an array that holds a copy of [items].
  JsonArray(List<JsonValue> items) : items = List.unmodifiable(items);

  /// The items, in order; the list cannot be changed.
  final List<JsonValue> items;

  @override
  bool operator ==(Object other) {
    if (other is! JsonArray || other.items.length != items.length) {
      return false;
    }
    for (var i = 0; i < items.length; i++) {
      if (items[i] != other.items[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(items);

  @override
  String toString() => '[${items.join(',')}]';
}

/// An object of a `json` tree: unique string keys in ascending order of their UTF-8 bytes, the one
/// order of the wire (OT-WIRE-540, OT-WIRE-511).
final class JsonObject extends JsonValue {
  /// Creates an object from [entries] that are already in wire order: strictly ascending by key
  /// (compare with [MapKeyOrder.compare]).
  ///
  /// Throws an [ArgumentError] when a key is repeated or out of order, so an object that exists is an
  /// object that can be written.
  JsonObject(List<MapEntry<String, JsonValue>> entries)
    : entries = List.unmodifiable(entries) {
    for (var i = 1; i < entries.length; i++) {
      if (MapKeyOrder.compare(entries[i - 1].key, entries[i].key) >= 0) {
        throw ArgumentError.value(
          entries[i].key,
          'entries',
          'keys must be unique and ascending by their UTF-8 bytes',
        );
      }
    }
  }

  /// Creates an object from [members], sorting its keys into wire order.
  factory JsonObject.fromMap(Map<String, JsonValue> members) => JsonObject(
    members.entries.toList()..sort((a, b) => MapKeyOrder.compare(a.key, b.key)),
  );

  /// The entries in wire order; the list cannot be changed.
  final List<MapEntry<String, JsonValue>> entries;

  /// The value of [key], or null when the object has no such key.
  JsonValue? operator [](String key) {
    var low = 0;
    var high = entries.length - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      final order = MapKeyOrder.compare(entries[middle].key, key);
      if (order == 0) {
        return entries[middle].value;
      }
      if (order < 0) {
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (other is! JsonObject || other.entries.length != entries.length) {
      return false;
    }
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].key != other.entries[i].key ||
          entries[i].value != other.entries[i].value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final entry in entries) ...[entry.key, entry.value],
  ]);

  @override
  String toString() =>
      '{${entries.map((e) => '"${e.key}":${e.value}').join(',')}}';
}
