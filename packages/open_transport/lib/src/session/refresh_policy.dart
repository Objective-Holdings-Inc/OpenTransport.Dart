// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';

import 'session_principal.dart';

/// Check 5 of OT-SES-252: the server's refresh policy.
///
/// The default accepts only a newer `iat` when both credentials have one.
abstract interface class RefreshPolicy {
  /// Whether the new principal may replace the previous one.
  ///
  /// The answer may be a future: the server waits for it inside the one refresh deadline it shares
  /// with the credential validation (`SessionOptions.refreshValidationDeadline`, OT-SES-261). When the
  /// deadline passes first, or the policy throws or fails, the session closes `internal-error` and a
  /// late answer is discarded. A policy that blocks its caller synchronously cannot be interrupted on
  /// one isolate (OpenTransport issue 67); its answer is then discarded because the deadline passed.
  FutureOr<bool> accept(SessionPrincipal previous, SessionPrincipal incoming);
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
