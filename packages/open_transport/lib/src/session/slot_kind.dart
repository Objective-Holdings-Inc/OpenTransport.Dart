/// The parameter kinds this slice reads on `OPEN` (OT-SES-110).
enum SlotKind {
  /// A uuid.
  uuid,

  /// A nullable uuid (record hub `Open`).
  nullableUuid,

  /// An int32.
  int32,

  /// A date.
  date,

  /// A string.
  string,
}
