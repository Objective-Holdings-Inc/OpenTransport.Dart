// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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
