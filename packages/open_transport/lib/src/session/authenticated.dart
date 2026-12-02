/// The `Authenticated` protocol object: remaining lifetime in microseconds (OT-SES-221, OT-SES-224).
final class Authenticated {
  /// Builds an authenticated. [expiresInMicroseconds] MUST be greater than zero (OT-SES-111).
  const Authenticated(this.expiresInMicroseconds);

  /// The remaining lifetime, a duration of microseconds.
  final int expiresInMicroseconds;
}
