// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The credential cap of OT-SES-224 and the relative `expiresIn` on the wire.
abstract final class CredentialExpiry {
  /// The session expiry: the token's expiry, else the cap from [acceptedAt], never later than the cap.
  ///
  /// A validator's clock tolerance MUST NOT stretch this (OT-SES-224).
  static DateTime cap(
    DateTime acceptedAt,
    DateTime? tokenExpiry,
    Duration maximumLifetime,
  ) {
    if (maximumLifetime <= Duration.zero) {
      throw ArgumentError.value(
        maximumLifetime,
        'maximumLifetime',
        'must be greater than zero',
      );
    }
    final cap = acceptedAt.add(maximumLifetime);
    if (tokenExpiry == null) {
      return cap;
    }
    return tokenExpiry.isBefore(cap) ? tokenExpiry : cap;
  }

  /// Whether [expiry] is later than [now], so a lifetime on the wire is greater than zero.
  static bool isLaterThan(DateTime expiry, DateTime now) => expiry.isAfter(now);

  /// The relative lifetime in microseconds (OT-SES-111, OT-SES-224).
  static int expiresInMicroseconds(DateTime expiry, DateTime now) {
    final microseconds = expiry.difference(now).inMicroseconds;
    return microseconds <= 0 ? 0 : microseconds;
  }
}
