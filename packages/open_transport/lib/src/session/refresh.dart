/// The `Refresh` protocol object: a new bearer token of the session's subject (OT-SES-250).
final class Refresh {
  /// Builds a refresh. [token] is 1 to 8,192 UTF-8 bytes (OT-SES-111).
  const Refresh(this.token);

  /// The bearer token.
  final String token;
}
