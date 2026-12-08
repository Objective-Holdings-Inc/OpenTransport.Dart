/// An `AccountSummary` whose constructor requires a parameter that the catalog does not list.
library;

import 'package:uuid/uuid_value.dart';

import '../existing_contracts.dart' hide AccountSummary;

export '../existing_contracts.dart' hide AccountSummary;

/// One account of the caller, with one more thing to say.
final class AccountSummary {
  /// Creates a summary.
  const AccountSummary({
    required this.ageMicroseconds,
    required this.id,
    required this.kind,
    required this.label,
    required this.state,
    required this.note,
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

  /// Not in the catalog.
  final String note;
}
