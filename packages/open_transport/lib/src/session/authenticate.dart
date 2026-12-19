/// The `Authenticate` protocol object.
///
/// A null token is an anonymous session (OT-SES-226); this slice codecs it. A server that does not
/// set `SessionOptions.allowAnonymous` refuses it as a bad token (OT-SES-221).
final class Authenticate {
  /// Builds an authenticate. [token] is the bearer token, or null for an anonymous session.
  const Authenticate(this.token);

  /// The bearer token, or null.
  final String? token;
}
