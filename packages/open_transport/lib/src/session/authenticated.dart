// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The `Authenticated` protocol object: remaining lifetime in microseconds (OT-SES-221, OT-SES-224).
final class Authenticated {
  /// Builds an authenticated. [expiresInMicroseconds] MUST be greater than zero (OT-SES-111).
  const Authenticated(this.expiresInMicroseconds);

  /// The remaining lifetime, a duration of microseconds.
  final int expiresInMicroseconds;
}
