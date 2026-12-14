// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/session.dart';

/// Opaque tokens the session tests use. The library never parses them.
final class FixtureValidator implements CredentialValidator {
  /// The issuer of the member tokens.
  static const String issuer = 'https://issuer.example';

  final Map<String, CredentialValidation> _cached = {};
  DateTime? _firstIat;

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    if (token == null || token == 'refused' || token == 'anonymous') {
      return CredentialValidation.refused;
    }
    return _issue(token, now);
  }

  CredentialValidation _issue(String token, DateTime now) {
    switch (token) {
      case 'member':
        return _cachedToken(
          token,
          () => _member(
            's1',
            issuer,
            const ['member'],
            now,
            now.add(const Duration(seconds: 300)),
          ),
        );
      case 'member-renewed':
        return _member(
          's1',
          issuer,
          const ['member'],
          now,
          now.add(const Duration(seconds: 300)),
        );
      case 'member-replay':
        return _cachedToken(
          token,
          () => _member(
            's1',
            issuer,
            const ['member'],
            now,
            now.add(const Duration(seconds: 300)),
          ),
        );
      case 'member-stale':
        return _member(
          's1',
          issuer,
          const ['member'],
          now,
          now.add(const Duration(seconds: 60)),
        );
      case 'member-expired':
        return _member(
          's1',
          issuer,
          const ['member'],
          now.subtract(const Duration(seconds: 310)),
          now.subtract(const Duration(seconds: 10)),
        );
      case 'member-no-expiry':
        return _member('s1', issuer, const ['member'], now, null);
      case 'admin':
        return _member(
          's2',
          issuer,
          const ['admin'],
          now,
          now.add(const Duration(seconds: 300)),
        );
      case 'member-other-issuer':
        return _member(
          's1',
          'https://other.example',
          const ['member'],
          now,
          now.add(const Duration(seconds: 300)),
        );
      case 'member-promoted':
        return _member(
          's1',
          issuer,
          const ['member', 'admin'],
          now,
          now.add(const Duration(seconds: 300)),
        );
      case 'member-demoted':
        return _member(
          's1',
          issuer,
          const [],
          now,
          now.add(const Duration(seconds: 300)),
        );
      case 'member-old-iat':
        return _member(
          's1',
          issuer,
          const ['member'],
          (_firstIat ?? now).subtract(const Duration(seconds: 10)),
          now.add(const Duration(seconds: 600)),
        );
      case 'member-zero-lifetime':
        return _member('s1', issuer, const ['member'], now, now);
      case 'member-expired-in-tolerance':
        return _member(
          's1',
          issuer,
          const ['member'],
          now.subtract(const Duration(seconds: 180)),
          now.subtract(const Duration(seconds: 120)),
        );
      default:
        return CredentialValidation.refused;
    }
  }

  CredentialValidation _cachedToken(
    String token,
    CredentialValidation Function() mint,
  ) {
    final existing = _cached[token];
    if (existing != null) {
      return existing;
    }
    final minted = mint();
    _cached[token] = minted;
    return minted;
  }

  CredentialValidation _member(
    String subject,
    String issuer,
    List<String> roles,
    DateTime issuedAt,
    DateTime? expiry,
  ) {
    if (_firstIat == null && subject == 's1') {
      _firstIat = issuedAt;
    }
    return CredentialValidation.accept(
      SessionPrincipal(
        subject: subject,
        issuer: issuer,
        roles: roles,
        issuedAt: issuedAt,
      ),
      expiry: expiry,
    );
  }
}
