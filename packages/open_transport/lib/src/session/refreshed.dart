/// The `Refreshed` protocol object: the new remaining lifetime in microseconds (OT-SES-253).
final class Refreshed {
  /// Builds a refreshed. [expiresInMicroseconds] MUST be greater than zero (OT-SES-111).
  const Refreshed(this.expiresInMicroseconds);

  /// The remaining lifetime, a duration of microseconds.
  final int expiresInMicroseconds;
}
