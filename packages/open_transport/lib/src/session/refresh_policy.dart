import 'session_principal.dart';

/// Check 5 of OT-SES-252: the server's refresh policy.
///
/// The default accepts only a newer `iat` when both credentials have one.
abstract interface class RefreshPolicy {
  /// Whether the new principal may replace the previous one.
  bool accept(SessionPrincipal previous, SessionPrincipal incoming);
}

/// The default policy of OT-SES-252 check 5: a newer `iat` when both have one.
final class DefaultRefreshPolicy implements RefreshPolicy {
  /// The single instance.
  const DefaultRefreshPolicy();

  /// The single instance.
  static const DefaultRefreshPolicy instance = DefaultRefreshPolicy();

  @override
  bool accept(SessionPrincipal previous, SessionPrincipal incoming) {
    final previousIat = previous.issuedAt;
    final nextIat = incoming.issuedAt;
    if (previousIat != null && nextIat != null) {
      return nextIat.isAfter(previousIat);
    }
    return true;
  }
}
