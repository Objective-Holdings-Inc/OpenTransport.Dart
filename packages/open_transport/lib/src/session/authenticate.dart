// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The `Authenticate` protocol object.
///
/// A null token is an anonymous session (OT-SES-226); this slice codecs it and a server that serves
/// no anonymous operation refuses it as a bad token (OT-SES-221).
final class Authenticate {
  /// Builds an authenticate. [token] is the bearer token, or null for an anonymous session.
  const Authenticate(this.token);

  /// The bearer token, or null.
  final String? token;
}
