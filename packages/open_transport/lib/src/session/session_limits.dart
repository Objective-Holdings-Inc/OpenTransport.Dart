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

  /// What a frame that a side holds is charged beyond its payload, the object that holds it (OT-SES-930).
  static const int frameHoldOverhead = 64;

  /// Bytes buffered per session, received and queued to send: 16 MiB (OT-SES-930, OT-SES-950).
  static const int sessionBufferedBytes = 16 * 1024 * 1024;

  /// A WebSocket side that has received nothing for this many seconds closes the connection with a
  /// close frame that carries no status code (OT-SES-940). A ping or a pong counts as received.
  static const int webSocketSilenceSeconds = 30;

  /// Calls queued on one client channel before `client-too-slow` (OT-SES-613). A server may not raise it.
  static const int clientChannelQueueCalls = 1024;

  /// Payload bytes queued on one client channel before `client-too-slow` (OT-SES-613): the message limit.
  static const int clientChannelQueueBytes = messagePayload;

  /// The deadline of a terminal frame that the session writes itself, in seconds (OT-SES-944).
  static const int terminalWriteDeadlineSeconds = 5;

  /// Ceiling of `terminalWriteDeadline`, in seconds (OT-SES-944, section 12).
  static const int terminalWriteDeadlineCeilingSeconds = 30;

  /// Operation streams open at once per session (OT-SES-951).
  static const int operationStreams = 98;

  /// Handshake: `HELLO` and `AUTHENTICATE` after the session is established, in seconds.
  static const int handshakeTimeoutSeconds = 10;

  /// `OPEN` after an operation stream opened, in seconds; past it the stream is reset `timeout` and
  /// its slot of [operationStreams] is released (section 12).
  static const int openDeadlineSeconds = 10;

  /// Default WebTransport idle timeout, in seconds (OT-SES-021). The floor is the same value.
  static const int idleTimeoutSeconds = 30;

  /// Floor of `idleTimeout`, in seconds. Below this is refused before serving (OT-SES-021).
  static const int idleTimeoutFloorSeconds = 30;

  /// Default WebTransport keep-alive interval, in seconds (OT-SES-021). Also the maximum: the
  /// server must not send this traffic less often.
  static const int keepAliveIntervalSeconds = 10;

  /// Minimum `keepAliveInterval`, in seconds. Below this is refused before serving (OT-SES-021).
  static const int keepAliveIntervalMinimumSeconds = 1;

  /// Maximum `keepAliveInterval`, in seconds (OT-SES-021).
  static const int keepAliveIntervalMaximumSeconds = 10;

  /// Default credential lifetime from the moment the server accepted the token, in hours.
  static const int maximumCredentialLifetimeHours = 1;

  /// The floor of `maximumCredentialLifetime`, in seconds: the floor of the refresh schedule (OT-SES-224). The ceiling is
  /// [expiresInCeilingMicroseconds], 24 hours.
  static const int maximumCredentialLifetimeFloorSeconds = 30;

  /// Default grace after the credential's expiry, in seconds.
  static const int expiryGraceSeconds = 5;

  /// Ceiling of the expiry grace, in seconds.
  static const int expiryGraceCeilingSeconds = 30;

  /// Minimum seconds between accepted `REFRESH` frames (OT-SES-252 check 1).
  static const int refreshMinIntervalSeconds = 5;

  /// Default seconds a re-judge waits (OT-SES-259). Unset `SessionOptions.rejudgeDeadline`
  /// is this value.
  static const int rejudgeDeadlineSeconds = 5;

  /// Ceiling of `rejudgeDeadline`, in seconds (OT-SES-259).
  static const int rejudgeDeadlineCeilingSeconds = 30;

  /// Default seconds one `REFRESH` may spend in the credential validation and the refresh policy
  /// (OT-SES-261), counted from the start of the validation. Unset
  /// `SessionOptions.refreshValidationDeadline` is this value. A validator that yields is cut off at
  /// the deadline; a validator or a policy that blocks its caller cannot be interrupted on one
  /// isolate, but an answer that arrives at or after the deadline is discarded and the session
  /// closes `internal-error`.
  static const int refreshValidationDeadlineSeconds = 10;

  /// Ceiling of `refreshValidationDeadline`, in seconds (OT-SES-261).
  static const int refreshValidationDeadlineCeilingSeconds = 30;

  /// Maximum `REFRESH` frames in sixty seconds (OT-SES-256).
  static const int refreshFloodCount = 10;

  /// The window of the `REFRESH` flood count, in seconds.
  static const int refreshFloodWindowSeconds = 60;

  /// The floor of the automatic refresh, in seconds (OT-SES-265): the first `REFRESH` of a client is sent no sooner than this
  /// after it read `AUTHENTICATED`, and each later one no sooner than this after the previous `REFRESH` that was answered with
  /// `REFRESHED`.
  static const int refreshFloorSeconds = 10;

  /// The ceiling of `expiresIn` on the wire, in microseconds: 24 hours (OT-SES-111, OT-SES-224).
  static const int expiresInCeilingMicroseconds = 86400000000;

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
