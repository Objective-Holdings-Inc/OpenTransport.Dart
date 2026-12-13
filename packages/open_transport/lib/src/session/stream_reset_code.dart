// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The stream reset codes of spec/session.md section 7.1 (OT-SES-500).
enum StreamResetCode {
  /// `cancel` (0).
  cancel(0, 'cancel'),

  /// `refused` (1).
  refused(1, 'refused'),

  /// `frame-error` (2).
  frameError(2, 'frame-error'),

  /// `too-large` (3).
  tooLarge(3, 'too-large'),

  /// `timeout` (4).
  timeout(4, 'timeout'),

  /// `overloaded` (5).
  overloaded(5, 'overloaded'),

  /// `internal-error` (6).
  internalError(6, 'internal-error');

  /// The wire byte and the name of OT-SES-500.
  const StreamResetCode(this.wire, this.reason);

  /// The reset code on the wire, one byte.
  final int wire;

  /// The name of the code.
  final String reason;

  /// Maps a byte to a reset code; an unknown byte is [internalError] (OT-SES-500).
  static StreamResetCode fromByte(int value) {
    for (final code in values) {
      if (code.wire == value) {
        return code;
      }
    }
    return StreamResetCode.internalError;
  }
}
