// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'frame_reason.dart';
import 'frame_type.dart';
import 'session_frame.dart';
import 'session_limits.dart';
import 'session_transport_kind.dart';
import 'session_varint.dart';

/// The outcome of [FrameCodec.tryRead].
final class FrameRead {
  /// A successful read of [frame], consuming [consumed] bytes.
  const FrameRead.ok(this.frame, this.consumed) : reason = FrameReason.none;

  /// A refused read; [consumed] is 0.
  const FrameRead.refuse(this.reason) : frame = null, consumed = 0;

  /// The first fault of OT-SES-106, or [FrameReason.none].
  final FrameReason reason;

  /// The frame when [reason] is [FrameReason.none].
  final SessionFrame? frame;

  /// The bytes of the frame when the read succeeds; 0 on a refusal.
  final int consumed;
}

/// The frame layout of spec/session.md section 3.1: one type byte, a shortest QUIC varint length,
/// then that many payload bytes.
///
/// A reader judges faults in the order of OT-SES-106 and never buffers a payload above the limit.
abstract final class FrameCodec {
  /// Reads one frame from the start of [input].
  static FrameRead tryRead(
    Uint8List input,
    SessionTransportKind transport,
    int messageLimit,
  ) {
    if (input.isEmpty) {
      return const FrameRead.refuse(FrameReason.underRead);
    }
    final type = FrameType.tryParse(input[0]);
    if (type == null) {
      return const FrameRead.refuse(FrameReason.unknownFrame);
    }
    if (type == FrameType.reset &&
        transport == SessionTransportKind.webTransport) {
      return const FrameRead.refuse(FrameReason.frameOrder);
    }
    final lengthRead = SessionVarint.tryRead(input, 1);
    if (lengthRead.reason != FrameReason.none) {
      return FrameRead.refuse(lengthRead.reason);
    }
    final length = lengthRead.value;
    if (type == FrameType.end || type == FrameType.drain) {
      if (length != 0) {
        return const FrameRead.refuse(FrameReason.frameLength);
      }
    } else if (type == FrameType.reset && length != 1) {
      return const FrameRead.refuse(FrameReason.frameLength);
    }
    final limit = SessionLimits.payloadLimit(type, messageLimit);
    if (length > limit || length > SessionLimits.frameCeiling) {
      return const FrameRead.refuse(FrameReason.frameTooLarge);
    }
    final offset = lengthRead.nextOffset;
    if (offset > input.length - length) {
      return const FrameRead.refuse(FrameReason.underRead);
    }
    final payload = Uint8List.sublistView(input, offset, offset + length);
    final resetCode = type == FrameType.reset ? payload[0] : null;
    return FrameRead.ok(
      SessionFrame(type, payload, resetCode: resetCode),
      offset + length,
    );
  }

  /// Writes [frame] as type, shortest length, payload.
  static Uint8List write(SessionFrame frame) {
    final output = BytesBuilder(copy: false)..addByte(frame.type.wire);
    SessionVarint.write(output, frame.payload.length);
    if (frame.payload.isNotEmpty) {
      output.add(frame.payload);
    }
    return output.takeBytes();
  }
}
