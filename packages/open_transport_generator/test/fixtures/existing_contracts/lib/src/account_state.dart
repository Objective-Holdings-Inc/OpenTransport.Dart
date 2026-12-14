// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The state of an account.
enum AccountState {
  /// Waiting for the user.
  pending,

  /// In use.
  connected,

  /// Needs the user again.
  expired,

  /// Cannot be used.
  failed,
}
