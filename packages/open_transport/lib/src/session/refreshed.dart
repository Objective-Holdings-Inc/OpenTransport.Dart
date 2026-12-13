// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The `Refreshed` protocol object: the new remaining lifetime in microseconds (OT-SES-253).
final class Refreshed {
  /// Builds a refreshed. [expiresInMicroseconds] MUST be greater than zero (OT-SES-111).
  const Refreshed(this.expiresInMicroseconds);

  /// The remaining lifetime, a duration of microseconds.
  final int expiresInMicroseconds;
}
