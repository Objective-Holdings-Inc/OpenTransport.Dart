// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// A `ConnectorKind` without the value `storage` of the catalog.
library;

export '../existing_contracts.dart' hide ConnectorKind;

/// The kind of a connector, with one less.
enum ConnectorKind {
  /// A mailbox.
  mail,

  /// A calendar.
  calendar,
}
