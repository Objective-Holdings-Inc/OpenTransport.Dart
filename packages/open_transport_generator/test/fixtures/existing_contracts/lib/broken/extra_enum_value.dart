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
