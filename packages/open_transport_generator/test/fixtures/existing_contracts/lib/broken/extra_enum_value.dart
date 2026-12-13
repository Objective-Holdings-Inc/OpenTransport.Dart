// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// A `ConnectorKind` with a value the catalog does not list: the generated writer has no integer for it.
library;

export '../existing_contracts.dart' hide ConnectorKind;

/// The kind of a connector, with one more.
enum ConnectorKind {
  /// A mailbox.
  mail,

  /// A calendar.
  calendar,

  /// A file store.
  storage,

  /// Not in the catalog.
  archive,
}
