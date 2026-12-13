// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

/// A `PUSH` protocol object: the operation key and the already-encoded response value (OT-SES-611).
final class Push {
  /// Builds a push. [value] is copied so the caller may reuse the input buffer.
  Push(this.operation, Uint8List value) : value = Uint8List.fromList(value);

  /// The push operation key.
  final String operation;

  /// The encoded response of the push, in the session codec.
  final Uint8List value;
}
