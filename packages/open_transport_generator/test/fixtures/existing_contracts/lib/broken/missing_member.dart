// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// A `AccountSummary` without the member `ageMicroseconds` of the catalog: the generated code must not compile against it.
library;

import 'package:uuid/uuid_value.dart';

import '../existing_contracts.dart' hide AccountSummary;

export '../existing_contracts.dart' hide AccountSummary;

/// One account of the caller, without its age.
final class AccountSummary {
  /// Creates a summary.
  const AccountSummary({
    required this.id,
    required this.kind,
    required this.label,
    required this.state,
  });

  /// The id of the account.
  final UuidValue id;

  /// The kind of connector.
  final ConnectorKind kind;

  /// The label the user gave.
  final String label;

  /// The state.
  final AccountState state;
}
