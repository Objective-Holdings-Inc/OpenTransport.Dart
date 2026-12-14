// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'frame_codec.dart';
import 'frame_reason.dart';
import 'session_frame.dart';
import 'session_transport_kind.dart';
import 'session_varint.dart';

/// The outcome of [WebsocketMessage.tryRead].
final class WebsocketRead {
  /// A successful read of [streamId] and [frame].
  const WebsocketRead.ok(this.streamId, this.frame) : reason = FrameReason.none;

  /// A refused read.
  const WebsocketRead.refuse(this.reason) : streamId = 0, frame = null;

  /// The first fault, or [FrameReason.none].
  final FrameReason reason;

  /// The stream id when the read succeeds.
  final int streamId;

  /// The frame when the read succeeds.
  final SessionFrame? frame;
}

/// A WebSocket session message (OT-SES-900): a shortest QUIC varint stream id and exactly one frame.
///
/// Extra bytes after the frame are [FrameReason.frameLength].
abstract final class WebsocketMessage {
  /// Reads one binary WebSocket message.
  static WebsocketRead tryRead(Uint8List input, int messageLimit) {
    final idRead = SessionVarint.tryRead(input, 0);
    if (idRead.reason != FrameReason.none) {
      return WebsocketRead.refuse(idRead.reason);
    }
    final rest = Uint8List.sublistView(input, idRead.nextOffset);
    final frameRead = FrameCodec.tryRead(
      rest,
      SessionTransportKind.webSocket,
      messageLimit,
    );
    if (frameRead.reason != FrameReason.none) {
      return WebsocketRead.refuse(frameRead.reason);
    }
    if (idRead.nextOffset + frameRead.consumed != input.length) {
      return const WebsocketRead.refuse(FrameReason.frameLength);
    }
    return WebsocketRead.ok(idRead.value, frameRead.frame);
  }

  /// Writes a stream id and one frame.
  static Uint8List write(int streamId, SessionFrame frame) {
    final output = BytesBuilder(copy: false);
    SessionVarint.write(output, streamId);
    output.add(FrameCodec.write(frame));
    return output.takeBytes();
  }
}
