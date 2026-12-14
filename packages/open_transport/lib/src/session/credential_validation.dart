// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'session_principal.dart';

/// The outcome of [CredentialValidator.validate].
///
/// The library never parses the token; expiry is the token's own `exp` (or introspection), not
/// stretched by clock tolerance (OT-SES-224).
final class CredentialValidation {
  const CredentialValidation._(this.accepted, this.principal, this.expiry);

  /// An accepted validation. [expiry] null means the server cap supplies one.
  factory CredentialValidation.accept(
    SessionPrincipal principal, {
    DateTime? expiry,
  }) => CredentialValidation._(true, principal, expiry);

  /// A refused validation.
  static const CredentialValidation refused = CredentialValidation._(
    false,
    null,
    null,
  );

  /// Whether the token is a valid session token.
  final bool accepted;

  /// The principal when [accepted] is true.
  final SessionPrincipal? principal;

  /// The token's expiry; null is capped to the maximum credential lifetime.
  final DateTime? expiry;
}

/// A server-side credential validator. The library never parses tokens itself.
abstract interface class CredentialValidator {
  /// Validates a bearer token. A null token (an anonymous session, OT-SES-226) never reaches the
  /// validator: the server opens it only with `SessionOptions.allowAnonymous`, with no principal.
  ///
  /// [now] is the validator's clock; tolerance may apply to `nbf` and `iat` only (OT-SES-224).
  Future<CredentialValidation> validate(String token, DateTime now);
}
