// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:uuid/uuid_value.dart';

import 'bits.dart';
import 'uuid_text.dart';

/// The order of map keys on the wire (OT-WIRE-511, OT-WIRE-513): ascending by the unsigned bytes of the
/// keys' UTF-8 encoding, which is the order of their Unicode code points, and for a map with uuid keys
/// by the 16 unsigned bytes of the uuid ([compareUuid]).
///
/// A Dart `String` compares by UTF-16 code unit, which differs for a supplementary character against
/// U+E000 to U+FFFF, so a writer that sorts the keys of a `Map` sorts with [compare].
abstract final class MapKeyOrder {
  /// Compares two well-formed keys by the UTF-8 bytes they encode to, without encoding them:
  /// negative when [left] sorts first, zero when the keys are equal, positive when [right] sorts
  /// first.
  static int compare(String left, String right) {
    final shortest = left.length < right.length ? left.length : right.length;
    for (var i = 0; i < shortest; i++) {
      var a = left.codeUnitAt(i);
      var b = right.codeUnitAt(i);
      if (a == b) {
        continue;
      }
      if (a >= 0xd800 && b >= 0xd800) {
        // Surrogates (the supplementary planes) sort after U+E000 to U+FFFF in UTF-8, so lift them
        // above it.
        a = a >= 0xe000 ? a - 0x800 : a + 0x2000;
        b = b >= 0xe000 ? b - 0x800 : b + 0x2000;
      }
      return a < b ? -1 : 1;
    }
    return left.length.compareTo(right.length);
  }

  /// Compares two uuid keys by their 16 bytes as unsigned values, first byte first (OT-WIRE-513): negative
  /// when [left] sorts first, zero when they hold the same 128 bits, positive when [right] sorts first.
  ///
  /// A writer that sorts the keys of a `Map<UuidValue, V>` sorts with this and never with `UuidValue.uuid`:
  /// a `UuidValue` keeps the text it was built with, and the text of `B0000000-...` sorts before that of
  /// `a0000000-...` although its bytes sort after. Two values that differ only in the case of their text
  /// are one key (zero), and `writeMapUuidKey` refuses the second as `duplicate-key`. A value whose text
  /// is no uuid sorts before every uuid, and two such values by their text, so a sort never throws; the
  /// writer then refuses it as `non-canonical-text`.
  static int compareUuid(UuidValue left, UuidValue right) {
    final a = uuidBitsOf(left);
    final b = uuidBitsOf(right);
    if (a == null || b == null) {
      return a == null && b == null
          ? left.uuid.compareTo(right.uuid)
          : (a == null ? -1 : 1);
    }
    if (a.$1 != b.$1) {
      return unsignedLess(a.$1, b.$1) ? -1 : 1;
    }
    if (a.$2 != b.$2) {
      return unsignedLess(a.$2, b.$2) ? -1 : 1;
    }
    return 0;
  }
}
