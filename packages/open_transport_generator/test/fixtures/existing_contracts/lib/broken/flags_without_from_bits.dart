// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// An `AccountRights` flags class with the getter `bits` and no `fromBits`: the generated reader has no way to build a
/// value from the wire integer.
library;

export '../existing_contracts.dart' hide AccountRights;

/// The rights on an account, without `fromBits`.
final class AccountRights {
  /// Builds a value of the integer [bits], with no check.
  const AccountRights(this.bits);

  /// Read.
  static const AccountRights view = AccountRights(1);

  /// Change.
  static const AccountRights update = AccountRights(2);

  /// Change and one more bit.
  static const AccountRights edit = AccountRights(6);

  /// Delete.
  static const AccountRights remove = AccountRights(8);

  /// The integer of the wire form.
  final int bits;
}
