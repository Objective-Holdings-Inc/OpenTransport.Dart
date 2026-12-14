// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:collection/collection.dart';
import 'package:uuid/uuid_value.dart';

import 'account_summary.dart';

/// The accounts of the caller by id.
final class AccountIndex {
  /// Creates an index.
  const AccountIndex({required this.byId});

  /// The accounts by id.
  final Map<UuidValue, AccountSummary> byId;

  @override
  bool operator ==(Object other) =>
      other is AccountIndex &&
      const MapEquality<UuidValue, AccountSummary>().equals(other.byId, byId);

  @override
  int get hashCode => const MapEquality<UuidValue, AccountSummary>().hash(byId);
}
