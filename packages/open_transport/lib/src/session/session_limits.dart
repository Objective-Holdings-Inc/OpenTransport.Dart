import 'frame_type.dart';

/// The defaults and ceilings of spec/session.md section 12 (OT-SES-950).
abstract final class SessionLimits {
  /// Payload of a `MESSAGE` or `PUSH`: 4 MiB, also the ceiling.
  static const int messagePayload = 4 * 1024 * 1024;

  /// Payload of `HELLO`, `AUTHENTICATE`, `AUTHENTICATED`, `REFRESH`, `REFRESHED` and `OPEN`: 16 KiB.
  static const int controlPayload = 16 * 1024;

  /// Payload of a `PROBLEM`: 64 KiB.
  static const int problemPayload = 64 * 1024;

  /// Ceiling of every frame: 16 MiB (OT-WIRE-602, OT-SES-101).
  static const int frameCeiling = 16 * 1024 * 1024;

  /// A bearer token is 1 to 8,192 UTF-8 bytes (OT-SES-111).
  static const int tokenUtf8Bytes = 8192;

  /// Operation streams open at once per session (OT-SES-951).
  static const int operationStreams = 98;

  /// Handshake: `HELLO` and `AUTHENTICATE` after the session is established, in seconds.
  static const int handshakeTimeoutSeconds = 10;

  /// Default credential lifetime from the moment the server accepted the token, in hours.
  static const int maximumCredentialLifetimeHours = 1;

  /// Default grace after the credential's expiry, in seconds.
  static const int expiryGraceSeconds = 5;

  /// Ceiling of the expiry grace, in seconds.
  static const int expiryGraceCeilingSeconds = 30;

  /// Minimum seconds between accepted `REFRESH` frames (OT-SES-252 check 1).
  static const int refreshMinIntervalSeconds = 5;

  /// How long a re-judge waits for a demoted stream's in-flight write and its handler.
  ///
  /// OT-SES-253 names no duration. Section 14 requires every server wait to have a
  /// deadline, and the read deadlines of OT-SES-510 are a different rule, so this is
  /// the server default for that wait. When it expires the stream is reset
  /// `internal-error`: the reset used when a `PROBLEM` cannot be sent.
  static const int rejudgeDeadlineSeconds = 5;

  /// Maximum `REFRESH` frames in sixty seconds (OT-SES-256).
  static const int refreshFloodCount = 10;

  /// The window of the `REFRESH` flood count, in seconds.
  static const int refreshFloodWindowSeconds = 60;

  /// Default client `refreshBeforeExpiration`, in minutes (OT-SES-258).
  static const int refreshBeforeExpirationMinutes = 5;

  /// The payload limit of [type], or [messageLimit] for `MESSAGE` and `PUSH`.
  static int payloadLimit(FrameType type, int messageLimit) {
    switch (type) {
      case FrameType.end:
      case FrameType.drain:
        return 0;
      case FrameType.reset:
        return 1;
      case FrameType.problem:
        return problemPayload;
      case FrameType.message:
      case FrameType.push:
        return messageLimit;
      case FrameType.hello:
      case FrameType.authenticate:
      case FrameType.authenticated:
      case FrameType.refresh:
      case FrameType.refreshed:
      case FrameType.open:
        return controlPayload;
    }
  }
}
