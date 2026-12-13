// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The one-byte frame types of spec/session.md section 3.2 (OT-SES-100).
enum FrameType {
  /// `HELLO` (01), control stream, first frame of each direction.
  hello(0x01),

  /// `AUTHENTICATE` (02), client, control stream, after [hello], once.
  authenticate(0x02),

  /// `AUTHENTICATED` (03), server, control stream, after [hello], once.
  authenticated(0x03),

  /// `DRAIN` (04), server, control stream, at most once, no payload.
  drain(0x04),

  /// `REFRESH` (05), client, control stream, after readiness.
  refresh(0x05),

  /// `REFRESHED` (06), server, the answer to an accepted [refresh].
  refreshed(0x06),

  /// `OPEN` (10), client, first frame of an operation stream.
  open(0x10),

  /// `MESSAGE` (11), either side, an operation stream.
  message(0x11),

  /// `END` (12), either side, terminal, no payload.
  end(0x12),

  /// `PROBLEM` (13), server, terminal on an operation stream or before an authentication close.
  problem(0x13),

  /// `PUSH` (14), server, a client channel.
  push(0x14),

  /// `RESET` (20), WebSocket only, one-byte payload.
  reset(0x20);

  /// The wire type byte.
  const FrameType(this.wire);

  /// The type byte of spec/session.md section 3.2.
  final int wire;

  /// The member whose [wire] is [value], or null when section 3.2 does not define it (OT-SES-104).
  static FrameType? tryParse(int value) {
    for (final type in values) {
      if (type.wire == value) {
        return type;
      }
    }
    return null;
  }
}
