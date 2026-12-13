// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The principal a credential validator reports.
///
/// The library never parses a token (OT-SES-224); subject and issuer come from the validator.
final class SessionPrincipal {
  /// Builds a principal. [issuedAt] is the `iat` when the token has one.
  ///
  /// [roles] is copied; later mutation of the caller's list does not change the gate.
  SessionPrincipal({
    required this.subject,
    required this.issuer,
    required List<String> roles,
    this.issuedAt,
  }) : roles = List<String>.unmodifiable(List<String>.of(roles));

  /// The subject (`sub` of a JWT, or the validator's subject).
  final String subject;

  /// The issuer (`iss` of a JWT, or the validator's issuer).
  final String issuer;

  /// The roles the role gate of OT-SES-312 uses. Immutable.
  final List<String> roles;

  /// The `iat` when the token has one.
  final DateTime? issuedAt;

  /// Whether this principal is the same subject as [other] (OT-SES-252 check 3).
  bool sameSubject(SessionPrincipal other) =>
      subject == other.subject && issuer == other.issuer;

  /// Whether this principal holds any of [roles]; an empty list is no gate (OT-SES-312).
  bool holdsAny(List<String> roles) {
    if (roles.isEmpty) {
      return true;
    }
    for (final role in roles) {
      for (final held in this.roles) {
        if (role == held) {
          return true;
        }
      }
    }
    return false;
  }
}
