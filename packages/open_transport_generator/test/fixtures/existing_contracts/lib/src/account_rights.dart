// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The rights on an account: a flags type of the catalog, written by hand. The generated codecs need exactly two things
/// of it: `int get bits` (the wire integer) and `AccountRights.fromBits(int)` (the value of a wire integer, which throws
/// for a bit outside the declared bits). `edit` is a declared member of two bits, so the wire value 4 (one of them) is
/// valid although no member has that value and no OR of the constants builds it.
final class AccountRights {
  const AccountRights._(this.bits);

  /// The value of the wire integer [bits]; throws an [ArgumentError] for a bit that no declared member has.
  factory AccountRights.fromBits(int bits) {
    if (bits & ~_mask != 0) {
      throw ArgumentError.value(bits, 'bits', 'has an undeclared bit');
    }
    return AccountRights._(bits);
  }

  /// Read.
  static const AccountRights view = AccountRights._(1);

  /// Change.
  static const AccountRights update = AccountRights._(2);

  /// Change and one more bit: the member of two bits.
  static const AccountRights edit = AccountRights._(6);

  /// Delete.
  static const AccountRights remove = AccountRights._(8);

  /// The OR of the declared values.
  static const int _mask = 1 | 2 | 6 | 8;

  /// The integer of the wire form.
  final int bits;

  @override
  bool operator ==(Object other) =>
      other is AccountRights && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  @override
  String toString() => 'AccountRights($bits)';
}
