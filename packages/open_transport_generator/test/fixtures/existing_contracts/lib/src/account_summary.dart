// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:uuid/uuid_value.dart';

import 'account_state.dart';
import 'connector_kind.dart';

/// One account of the caller.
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

  /// The label the user gave.
  final String label;

  /// The state.
  final AccountState state;

  @override
  bool operator ==(Object other) =>
      other is AccountSummary &&
      other.ageMicroseconds == ageMicroseconds &&
      other.id == id &&
      other.kind == kind &&
      other.label == label &&
      other.state == state;

  @override
  int get hashCode => Object.hash(ageMicroseconds, id, kind, label, state);
}
