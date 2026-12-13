// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The client refresh schedule of OT-SES-258:
/// `max(L / 2, min(0.8 L, L - refreshBeforeExpiration))`.
abstract final class RefreshSchedule {
  /// The largest lifetime whose `0.8 L` arithmetic fits in a signed 63-bit int.
  ///
  /// Written as a shift because dart2js refuses a literal of this size. On JavaScript the value is not exact (its
  /// shifts have 32 bits), which cannot matter: `ensureExactIntegers()` refuses before a lifetime is read.
  static const int maxMicroseconds = (1 << 59) - 1;

  /// Whether [microseconds] is a lifetime the schedule can take (OT-SES-111, OT-SES-258).
  static bool canSchedule(int microseconds) =>
      microseconds > 0 && microseconds <= maxMicroseconds;

  /// The delay from the moment the client read a lifetime [lifetime].
  static Duration delay(Duration lifetime, Duration refreshBeforeExpiration) {
    if (lifetime <= Duration.zero) {
      throw ArgumentError.value(
        lifetime,
        'lifetime',
        'must be greater than zero',
      );
    }
    if (lifetime.inMicroseconds > maxMicroseconds) {
      throw ArgumentError.value(
        lifetime,
        'lifetime',
        'overflows the OT-SES-258 schedule arithmetic',
      );
    }
    final half = Duration(microseconds: lifetime.inMicroseconds ~/ 2);
    final eighty = Duration(microseconds: lifetime.inMicroseconds * 4 ~/ 5);
    final margin = lifetime - refreshBeforeExpiration;
    final inner = eighty < margin ? eighty : margin;
    return half > inner ? half : inner;
  }

  /// The backoff after a refused refresh other than `subject-changed`: 5, 10, 20, 40, then 60 s.
  static Duration backoff(int refusalCount) {
    if (refusalCount <= 0) {
      throw ArgumentError.value(
        refusalCount,
        'refusalCount',
        'must be greater than zero',
      );
    }
    switch (refusalCount) {
      case 1:
        return const Duration(seconds: 5);
      case 2:
        return const Duration(seconds: 10);
      case 3:
        return const Duration(seconds: 20);
      case 4:
        return const Duration(seconds: 40);
      default:
        return const Duration(seconds: 60);
    }
  }
}
