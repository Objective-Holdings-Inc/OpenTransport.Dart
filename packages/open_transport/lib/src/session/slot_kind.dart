// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The parameter kinds of `OPEN`: every kind a path parameter can have (OT-SES-110, OT-CAT-062), an enum as its underlying integer.
///
/// The order of the values is not on the wire (an index is never serialized) and follows no spec order; the .NET
/// `SlotKind` lists them in another order.
enum SlotKind {
  /// A uuid.
  uuid,

  /// A nullable uuid (record hub `Open`).
  nullableUuid,

  /// An int32.
  int32,

  /// A date.
  date,

  /// A string.
  string,

  /// A boolean.
  boolean,

  /// An int8.
  int8,

  /// An int16.
  int16,

  /// An int64.
  int64,

  /// An int128.
  int128,

  /// A uint8.
  uint8,

  /// A uint16.
  uint16,

  /// A uint32.
  uint32,

  /// A uint64.
  uint64,

  /// A uint128.
  uint128,

  /// A time.
  time,

  /// A datetime.
  dateTime,
}
