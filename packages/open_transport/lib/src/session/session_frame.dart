// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'frame_type.dart';
import 'stream_reset_code.dart';

/// One frame of spec/session.md section 3: a type, a bounded payload, and the reset code when the
/// type is `RESET`.
///
/// Immutable; the payload is a copy so the caller may reuse the input buffer.
final class SessionFrame {
  /// Builds a frame whose payload is copied.
  SessionFrame(this.type, Uint8List payload, {this.resetCode})
    : payload = Uint8List.fromList(payload);

  SessionFrame._copied(this.type, this.payload, {this.resetCode});

  /// An `END` frame.
  static final SessionFrame end = SessionFrame._copied(
    FrameType.end,
    Uint8List(0),
  );

  /// A `DRAIN` frame.
  static final SessionFrame drain = SessionFrame._copied(
    FrameType.drain,
    Uint8List(0),
  );

  /// A `RESET` frame with [code] as its one-byte payload.
  static SessionFrame reset(StreamResetCode code) => SessionFrame._copied(
    FrameType.reset,
    Uint8List.fromList([code.wire]),
    resetCode: code.wire,
  );

  /// The frame type.
  final FrameType type;

  /// The payload bytes, copied from the input.
  final Uint8List payload;

  /// The reset code when [type] is [FrameType.reset].
  final int? resetCode;
}
