// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import '../serialization/wire_reason.dart';
import 'duplex.dart';
import 'frame_type.dart';
import 'protocol_codec.dart';
import 'session_codec_kind.dart';
import 'session_frames.dart';
import 'session_transport_kind.dart';
import 'stream_reset_code.dart';

/// The client end of one hub's client channel (OT-SES-610, OT-SES-611).
final class SessionClientChannel {
  /// Builds a channel over an already-opened `<hub>/client` stream.
  SessionClientChannel({
    required this.stream,
    required this.codec,
    required this.transport,
    required Set<String> pushOperations,
  }) : _pushOperations = Set<String>.unmodifiable(pushOperations);

  /// The stream. A refusal resets it with `frame-error`.
  final DuplexStream stream;

  /// The session codec.
  final SessionCodecKind codec;

  /// The session transport.
  final SessionTransportKind transport;

  final Set<String> _pushOperations;

  /// Reads the next server frame.
  ///
  /// `END` and `PROBLEM` are returned as [SessionFrameRead.frame]. A `PUSH` whose operation is a
  /// push of this hub is returned the same way. Any other frame, or a `PUSH` whose operation is
  /// not in the hub set, resets `frame-error` and sets [SessionFrameRead.refused] (OT-SES-611).
  /// A clean finish is a null frame with [SessionFrameRead.refused] false (OT-SES-331).
  Future<SessionFrameRead> read() async {
    final read = await SessionFrames.read(stream, transport);
    final frame = read.frame;
    if (frame == null) {
      return read;
    }
    if (frame.type == FrameType.end || frame.type == FrameType.problem) {
      return read;
    }
    if (frame.type != FrameType.push) {
      await stream.reset(StreamResetCode.frameError);
      return const SessionFrameRead(refused: true);
    }
    final push = ProtocolCodec.readPush(codec, frame.payload);
    if (push.reason != WireReason.none ||
        push.value == null ||
        !_pushOperations.contains(push.value!.operation)) {
      await stream.reset(StreamResetCode.frameError);
      return const SessionFrameRead(refused: true);
    }
    return read;
  }
}
