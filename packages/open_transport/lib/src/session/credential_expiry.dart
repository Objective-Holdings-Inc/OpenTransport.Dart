import 'session_limits.dart';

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

  /// The relative lifetime in microseconds (OT-SES-111, OT-SES-224): at most [ceiling], the maximum credential lifetime
  /// (greater than zero and at most 24 hours). A wall clock that stepped back between the moment the expiry was computed and
  /// the moment the frame is sent would make `expiry - now` longer than the cap, and a lifetime above 24 hours is refused by
  /// every reader (OT-SES-111).
  static int expiresInMicroseconds(
    DateTime expiry,
    DateTime now,
    Duration ceiling,
  ) {
    if (ceiling <= Duration.zero ||
        ceiling.inMicroseconds > SessionLimits.expiresInCeilingMicroseconds) {
      throw ArgumentError.value(
        ceiling,
        'ceiling',
        'ceiling is greater than zero and at most 24 hours (OT-SES-111).',
      );
    }
    if (!expiry.isAfter(now)) {
      return 0;
    }
    final microseconds = expiry.difference(now).inMicroseconds;
    return microseconds <= 0 || microseconds > ceiling.inMicroseconds
        ? ceiling.inMicroseconds
        : microseconds;
  }
}
