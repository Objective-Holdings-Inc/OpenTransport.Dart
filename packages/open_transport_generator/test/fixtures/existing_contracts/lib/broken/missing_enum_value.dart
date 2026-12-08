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
