// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// An `AccountSummary` whose `label` is `dynamic`: the one wider type that only `strict-casts` refuses.
library;

import 'package:uuid/uuid_value.dart';

import '../existing_contracts.dart' hide AccountSummary;

export '../existing_contracts.dart' hide AccountSummary;

/// One account of the caller, with a label of no type.
final class AccountSummary {
  /// Creates a summary.
  const AccountSummary({
    required this.ageMicroseconds,
    required this.id,
    required this.kind,
    required this.label,
    required this.state,
  });

  /// The age of the account in microseconds.
  final int ageMicroseconds;

  /// The id of the account.
  final UuidValue id;

  /// The kind of connector.
  final ConnectorKind kind;

  /// The label, of no type.
  final dynamic label;

  /// The state.
  final AccountState state;
}
