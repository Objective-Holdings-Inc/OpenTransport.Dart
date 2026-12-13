// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'wire_exception.dart';
import 'wire_reason.dart';

/// Conversions to and from the `duration` kind: an int64 count of microseconds.
///
/// A Dart [Duration] has microsecond precision, so it converts both ways without loss; the
/// readers and writers take a [Duration] directly. This class bridges the one case a [Duration]
/// cannot express: a count of nanoseconds from a source with finer units, which a writer refuses
/// when it is not a whole number of microseconds (OT-WIRE-415).
abstract final class WireDuration {
  /// The microseconds of [nanoseconds] as a [Duration].
  ///
  /// Throws a [WireException]: `sub-microsecond` when the count is not a whole number of
  /// microseconds, `range` when the microseconds do not fit an int64.
  static Duration fromNanoseconds(BigInt nanoseconds) {
    if (nanoseconds.remainder(BigInt.from(1000)) != BigInt.zero) {
      throw WireException(
        WireReason.subMicrosecond,
        '$nanoseconds ns is not a whole number of microseconds',
      );
    }
    final microseconds = nanoseconds ~/ BigInt.from(1000);
    if (!microseconds.isValidInt) {
      throw WireException(
        WireReason.range,
        '$microseconds us does not fit an int64',
      );
    }
    return Duration(microseconds: microseconds.toInt());
  }
}
