import 'duplex.dart';
import 'frame_codec.dart';
import 'frame_reason.dart';
import 'session_frame.dart';
import 'session_limits.dart';
import 'session_transport_kind.dart';
import 'stream_reset_code.dart';

/// The outcome of [SessionFrames.read]: a frame, a clean finish, a refusal, or a peer reset.
final class SessionFrameRead {
  /// [frame] is set when the bytes were one well-formed frame.
  const SessionFrameRead({this.frame, this.refused = false, this.peerReset});

  /// The frame when the read succeeded.
  final SessionFrame? frame;

  /// Whether the bytes were refused, by the codec or by the binding of the stream. The stream was reset, or its session is closing
  /// (a server that refuses a message whose charge does not fit the budget closes the session `overloaded`, OT-SES-353).
  final bool refused;

  /// The peer's reset code when the peer reset the stream.
  final StreamResetCode? peerReset;
}

/// Reads one session frame from a duplex stream.
abstract final class SessionFrames {
  /// Reads one complete frame from [stream].
  ///
  /// A clean finish (FIN with no reset) has a null [SessionFrameRead.frame] and is not a
  /// success: the caller treats it as `missing-end` (OT-SES-331). A frame the codec refuses,
  /// or leftover bytes after the frame, resets [stream] with `frame-error` and sets
  /// [SessionFrameRead.refused], as does a stream that its binding refused ([DuplexStream.refusal]). A peer reset sets
  /// [SessionFrameRead.peerReset].
  static Future<SessionFrameRead> read(
    DuplexStream stream,
    SessionTransportKind transport,
  ) async {
    final raw = await stream.read();
    if (raw == null || raw.isEmpty) {
      if (stream.refusal != null) {
        return const SessionFrameRead(refused: true);
      }
      final reset = stream.peerReset;
      if (reset != null) {
        return SessionFrameRead(peerReset: reset);
      }
      return const SessionFrameRead();
    }
    final decoded = FrameCodec.tryRead(
      raw,
      transport,
      SessionLimits.messagePayload,
    );
    if (decoded.reason != FrameReason.none ||
        decoded.frame == null ||
        decoded.consumed != raw.length) {
      await stream.reset(
        decoded.reason == FrameReason.frameTooLarge
            ? StreamResetCode.tooLarge
            : StreamResetCode.frameError,
      );
      return const SessionFrameRead(refused: true);
    }
    return SessionFrameRead(frame: decoded.frame);
  }
}
