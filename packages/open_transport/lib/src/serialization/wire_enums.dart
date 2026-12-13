// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'wire_reason.dart';

/// The scalar part of the `enum` and `flags` kinds (OT-WIRE-500, OT-WIRE-501).
///
/// Both are integers on the wire, in the form of their declared underlying integer kind: read or write
/// the integer with that kind's reader or writer (`readInt32`, `writeUint8`, ...), then judge it here
/// against the declared values, which the generated code passes as a constant list. Nothing is looked
/// up by name. A member name as text never gets this far: it is `wrong-type` from the integer read.
///
/// A `uint64` underlying kind passes the 64-bit pattern of `Uint64.bits`; both checks work on patterns.
abstract final class WireEnums {
  /// Judges an enum value: it must be one of the [declared] values, on read and on write alike.
  /// Returns [WireReason.none] or [WireReason.undeclaredEnum].
  static WireReason checkEnum(int value, List<int> declared) =>
      declared.contains(value) ? WireReason.none : WireReason.undeclaredEnum;

  /// Judges a flags value: every set bit must lie in the union of the [declared] values; zero is
  /// legal. Returns [WireReason.none] or [WireReason.flagsMask].
  static WireReason checkFlags(int value, List<int> declared) {
    var union = 0;
    for (final member in declared) {
      union |= member;
    }
    return value & ~union == 0 ? WireReason.none : WireReason.flagsMask;
  }
}
