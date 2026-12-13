// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'wire_reason.dart';

/// Thrown by the exact helpers (value construction, conversion, arithmetic and strict parsing)
/// when the result does not exist, and carries the one [reason] the slot table names for it.
///
/// The wire path never throws for a refusal: a reader or writer returns a [WireReason]. A
/// helper that has no wire to report on throws this instead, because a Dart caller of
/// `a.addExact(b)` has nowhere else to receive the reason.
final class WireException implements Exception {
  /// Creates an exception for [reason] with a [message] that names the value.
  const WireException(this.reason, this.message);

  /// The reason the value was refused.
  final WireReason reason;

  /// What was refused.
  final String message;

  @override
  String toString() => 'WireException(${reason.code}): $message';
}
