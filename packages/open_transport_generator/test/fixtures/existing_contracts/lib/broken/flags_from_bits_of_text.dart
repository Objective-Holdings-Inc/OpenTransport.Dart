// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// An `AccountRights` flags class whose `fromBits` takes text: the integer the reader decodes is not text, so there is
/// no second wire form to build a value from.
library;

export '../existing_contracts.dart' hide AccountRights;

/// The rights on an account, built from text.
final class AccountRights {
  const AccountRights._(this.bits);

  /// The value of the text [bits].
  factory AccountRights.fromBits(String bits) =>
      AccountRights._(int.parse(bits));

  /// Read.
  static const AccountRights view = AccountRights._(1);

  /// Change.
  static const AccountRights update = AccountRights._(2);

  /// Change and one more bit.
  static const AccountRights edit = AccountRights._(6);

  /// Delete.
  static const AccountRights remove = AccountRights._(8);

  /// The integer of the wire form.
  final int bits;
}
