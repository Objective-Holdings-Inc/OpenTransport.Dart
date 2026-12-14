// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// An `AccountConnect` that is not a case of `AccountStreamMessage`, though the catalog says it is.
library;

import '../existing_contracts.dart' hide AccountConnect;

export '../existing_contracts.dart' hide AccountConnect;

/// The request to connect, which does not extend the union.
final class AccountConnect {
  /// Creates the request.
  const AccountConnect({required this.kind, required this.label});

  /// The kind of connector.
  final ConnectorKind kind;

  /// The label of the new account.
  final String label;
}
