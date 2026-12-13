// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// An `AccountRights` flags class with `fromBits` and no getter `bits`: the generated writer cannot read the integer.
library;

export '../existing_contracts.dart' hide AccountRights;

/// The rights on an account, without `bits`.
final class AccountRights {
  const AccountRights._(this._bits);

  /// The value of the wire integer [bits].
  factory AccountRights.fromBits(int bits) => AccountRights._(bits);

  /// Read.
  static const AccountRights view = AccountRights._(1);

  /// Change.
  static const AccountRights update = AccountRights._(2);

  /// Change and one more bit.
  static const AccountRights edit = AccountRights._(6);

  /// Delete.
  static const AccountRights remove = AccountRights._(8);

  final int _bits;

  /// The integer under another name: the codec does not find it.
  int get value => _bits;
}
