import 'slot_kind.dart';

/// One operation parameter: its catalog name and kind, in catalog order (OT-CAT-062).
final class ParameterSlot {
  /// Builds a slot.
  const ParameterSlot(this.name, this.kind);

  /// The wire name.
  final String name;

  /// The kind.
  final SlotKind kind;
}
