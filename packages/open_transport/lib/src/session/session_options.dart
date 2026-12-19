import 'refresh_policy.dart';
import 'session_clock.dart';
import 'session_limits.dart';
import 'session_principal.dart';

/// The server options of spec/session.md section 4.5 (informative) and section 12.
final class SessionOptions {
  /// Builds server options. Call [validate] before use.
  SessionOptions({
    required this.maxSessions,
    this.clock = const SystemSessionClock(),
    this.maximumCredentialLifetime = const Duration(
      hours: SessionLimits.maximumCredentialLifetimeHours,
    ),
    this.expiryGrace = const Duration(
      seconds: SessionLimits.expiryGraceSeconds,
    ),
    this.handshakeTimeout = const Duration(
      seconds: SessionLimits.handshakeTimeoutSeconds,
    ),
    this.idleTimeout = const Duration(
      seconds: SessionLimits.idleTimeoutSeconds,
    ),
    this.keepAliveInterval = const Duration(
      seconds: SessionLimits.keepAliveIntervalSeconds,
    ),
    this.terminalWriteDeadline = const Duration(
      seconds: SessionLimits.terminalWriteDeadlineSeconds,
    ),
    this.drainDeadline = const Duration(seconds: 30),
    this.rejudgeDeadline = const Duration(
      seconds: SessionLimits.rejudgeDeadlineSeconds,
    ),
    this.refreshValidationDeadline = const Duration(
      seconds: SessionLimits.refreshValidationDeadlineSeconds,
    ),
    this.sessionBufferBytes = SessionLimits.sessionBufferedBytes,
    this.refreshPolicy = DefaultRefreshPolicy.instance,
    this.allowAnonymous = false,
    this.onCredentialRefreshed,
    this.onHostFault,
    this.holdAuthentication,
  });

  /// The number of sessions the host holds at once, all transports together (OT-SES-005). It has no default and no ceiling, because
  /// the right number is the host's: it is required, and a value below one throws from [validate]. `SessionSlots(options)` holds it: a host takes a slot
  /// for each accepted `CONNECT` or upgrade and returns it when the transport has ended; a session server holds one session and
  /// does not count.
  final int maxSessions;

  /// The clock the handshake, expiry and refresh rate limits use.
  final SessionClock clock;

  /// The cap of OT-SES-224, default one hour: at least 30 seconds, the floor of the refresh schedule, and at most 24 hours. A
  /// value outside that range throws from [validate]; the library does not cap it silently.
  final Duration maximumCredentialLifetime;

  /// The deadline of OT-SES-944 for a terminal frame the session writes itself and for the terminal frame (`END` or `PROBLEM`) that a
  /// handler writes, default five seconds, greater than zero and at most thirty. A value outside that range throws from
  /// [validate]; the library does not cap it silently. It counts from the moment the frame is handed to the stream: when the
  /// transport has not taken the whole frame by then, the write is abandoned and the stream is reset `internal-error`, so that a
  /// peer that never reads a stream does not keep its operation slot.
  final Duration terminalWriteDeadline;

  /// The grace of OT-SES-225 after the credential's expiry, default five seconds, at most thirty.
  final Duration expiryGrace;

  /// The handshake wait of OT-SES-222, default ten seconds.
  final Duration handshakeTimeout;

  /// The WebTransport idle timeout of OT-SES-021, default thirty seconds. The floor is thirty
  /// seconds and the ceiling is one hour. A value outside that range throws; the library does
  /// not cap it silently. Zero is not a value of this option. This slice has no transport
  /// binding; the value is carried for the native binding to apply.
  final Duration idleTimeout;

  /// The WebTransport keep-alive interval of OT-SES-021, default ten seconds. The minimum is
  /// one second and ten seconds is also the maximum. A value outside that range throws; the
  /// library does not cap it silently. Zero is not a value of this option. The QUIC layer
  /// sends the PING. This is not a session frame. This slice has no transport binding; the
  /// value is carried for the native binding to apply.
  final Duration keepAliveInterval;

  /// After `DRAIN`, how long open streams may run before the session closes `going-away`.
  final Duration drainDeadline;

  /// The re-judge deadline of OT-SES-259, default five seconds, greater than zero and at most thirty.
  /// A value outside that range throws; the library does not cap it silently. When the deadline
  /// passes, the server resets the stream `internal-error` and writes no `PROBLEM`.
  final Duration rejudgeDeadline;

  /// The per-session byte budget of OT-SES-930 and section 12, default 16 MiB, in bytes. A server may lower it and never
  /// raise it: a value below one or above 16 MiB throws, and the library does not cap it silently. What this server
  /// charges to it is each call that the hub of a client channel has queued with `SessionServer.push` (OT-SES-613): its
  /// payload plus 64 bytes, from the moment it is queued until the transport has taken it. A session that would pass the
  /// budget closes `overloaded`; so a budget below the charge of one call (its payload plus 64 bytes, so any value below 65)
  /// closes the session at the first `push`: the server does that to itself, and the handshake and the control stream are
  /// not charged. The queues of all the hubs of the session share it. It is charged too for every `MESSAGE` a client sends and
  /// the payload of every `OPEN`: the payload plus 64 bytes for each value in it, counted by the walk of OT-SES-354 from the
  /// bytes, before the value is decoded (OT-SES-353); a message whose charge does not fit closes the session `overloaded` with no
  /// `PROBLEM`, and the charge is returned as soon as the message is handed to the handler or refused. Only a server uses the option; a
  /// client holds 16 MiB (the WebSocket client charges every frame it holds its payload plus 64 bytes).
  final int sessionBufferBytes;

  /// The deadline of OT-SES-261 for the credential validation of one `REFRESH` (check 2 of
  /// OT-SES-252) and the refresh policy (check 5), counted from the start of the validation,
  /// default ten seconds, greater than zero and at most thirty. A value outside that range throws;
  /// the library does not cap it silently. When the deadline passes, or the validator or the policy
  /// throws, the session closes `internal-error` and writes no `PROBLEM`.
  ///
  /// The deadline covers the validator and the refresh policy together. A validator or a policy that
  /// yields is cut off at the deadline. One that blocks its caller synchronously cannot be
  /// interrupted on one isolate (OpenTransport issue 67), so the session is held until it returns;
  /// its answer is then discarded because the deadline has passed, and the session closes
  /// `internal-error`.
  final Duration refreshValidationDeadline;

  /// Check 5 of OT-SES-252.
  final RefreshPolicy refreshPolicy;

  /// When true, a null `AUTHENTICATE` token opens an anonymous session (OT-SES-226): no principal,
  /// the validator is not called, and the session lasts [maximumCredentialLifetime]. That session
  /// may call only operations whose effective `security.roles` is `null` (`catalog.md` OT-CAT-120);
  /// every other `OPEN` (including `roles: []`) is 401 `unauthenticated` (OT-SES-316). This flag
  /// does not prevent an authenticated session from calling a `roles: null` operation. A `REFRESH`
  /// closes the anonymous session `protocol-violation` (OT-SES-250), and it closes `auth-expired`
  /// at the cap plus [expiryGrace] (OT-SES-225).
  ///
  /// Default false: a null token is refused as a bad token, `PROBLEM` 401 then the close
  /// `unauthenticated` (OT-SES-221), and the validator is not called either.
  final bool allowAnonymous;

  /// Raised after an accepted `REFRESH` (informative `onCredentialRefreshed`).
  final void Function(SessionPrincipal principal)? onCredentialRefreshed;

  /// Raised with what a host hook threw or failed with: the credential validator, the refresh policy,
  /// or an operation handler. It is for the host's log only; nothing of it reaches the wire, where
  /// the session closes `internal-error` or the call ends with `PROBLEM` 500 carrying the code name
  /// only (OT-SES-227, OT-SES-261, OT-SES-410). It runs after the session closed or the call ended
  /// (a failure that comes after its deadline passed is reported when it comes), so a hook that
  /// throws cannot keep either open. The hook must not throw: its own error is not swallowed, it
  /// is raised as an uncaught error of the zone, and for a session fault it also ends the run of
  /// the server (`SessionServer.dispose` rethrows it).
  final void Function(Object error, StackTrace stackTrace)? onHostFault;

  /// When set, the server waits for this future after it has judged `AUTHENTICATE` and before it
  /// writes `AUTHENTICATED`. Tests use it for OT-SES-223.
  final Future<void>? holdAuthentication;

  /// Throws when a value is outside the specification's ceiling.
  ///
  /// The idle timeout must be at least 30 s and at most one hour, and the keep-alive interval
  /// at least 1 s and at most 10 s (OT-SES-021).
  void validate() {
    if (expiryGrace < Duration.zero ||
        expiryGrace >
            const Duration(seconds: SessionLimits.expiryGraceCeilingSeconds)) {
      throw ArgumentError.value(
        expiryGrace,
        'expiryGrace',
        'expiryGrace is at most 30 seconds (OT-SES-225).',
      );
    }
    if (maxSessions < 1) {
      throw ArgumentError.value(
        maxSessions,
        'maxSessions',
        'maxSessions is at least 1 and has no default (OT-SES-005).',
      );
    }
    if (maximumCredentialLifetime <
            const Duration(
              seconds: SessionLimits.maximumCredentialLifetimeFloorSeconds,
            ) ||
        maximumCredentialLifetime >
            const Duration(
              microseconds: SessionLimits.expiresInCeilingMicroseconds,
            )) {
      throw ArgumentError.value(
        maximumCredentialLifetime,
        'maximumCredentialLifetime',
        'maximumCredentialLifetime is at least 30 seconds and at most 24 hours (OT-SES-224).',
      );
    }
    if (terminalWriteDeadline <= Duration.zero ||
        terminalWriteDeadline >
            const Duration(
              seconds: SessionLimits.terminalWriteDeadlineCeilingSeconds,
            )) {
      throw ArgumentError.value(
        terminalWriteDeadline,
        'terminalWriteDeadline',
        'terminalWriteDeadline is greater than zero and at most 30 seconds (OT-SES-944).',
      );
    }
    if (handshakeTimeout <= Duration.zero) {
      throw ArgumentError.value(
        handshakeTimeout,
        'handshakeTimeout',
        'must be greater than zero',
      );
    }
    if (idleTimeout <
            const Duration(seconds: SessionLimits.idleTimeoutFloorSeconds) ||
        idleTimeout >
            const Duration(
              hours: SessionLimits.maximumCredentialLifetimeHours,
            )) {
      throw ArgumentError.value(
        idleTimeout,
        'idleTimeout',
        'idleTimeout is at least 30 seconds and at most one hour (OT-SES-021).',
      );
    }
    if (keepAliveInterval <
            const Duration(
              seconds: SessionLimits.keepAliveIntervalMinimumSeconds,
            ) ||
        keepAliveInterval >
            const Duration(
              seconds: SessionLimits.keepAliveIntervalMaximumSeconds,
            )) {
      throw ArgumentError.value(
        keepAliveInterval,
        'keepAliveInterval',
        'keepAliveInterval is at least 1 second and at most 10 seconds (OT-SES-021).',
      );
    }
    if (drainDeadline < Duration.zero) {
      throw ArgumentError.value(
        drainDeadline,
        'drainDeadline',
        'must not be negative',
      );
    }
    if (rejudgeDeadline <= Duration.zero ||
        rejudgeDeadline >
            const Duration(
              seconds: SessionLimits.rejudgeDeadlineCeilingSeconds,
            )) {
      throw ArgumentError.value(
        rejudgeDeadline,
        'rejudgeDeadline',
        'rejudgeDeadline is greater than zero and at most 30 seconds (OT-SES-259).',
      );
    }
    if (sessionBufferBytes < 1 ||
        sessionBufferBytes > SessionLimits.sessionBufferedBytes) {
      throw ArgumentError.value(
        sessionBufferBytes,
        'sessionBufferBytes',
        'sessionBufferBytes is at least one byte and at most 16 MiB (OT-SES-930).',
      );
    }
    if (refreshValidationDeadline <= Duration.zero ||
        refreshValidationDeadline >
            const Duration(
              seconds: SessionLimits.refreshValidationDeadlineCeilingSeconds,
            )) {
      throw ArgumentError.value(
        refreshValidationDeadline,
        'refreshValidationDeadline',
        'refreshValidationDeadline is greater than zero and at most 30 seconds (OT-SES-261).',
      );
    }
  }
}

/// The client options of OT-SES-258 and appendix A.
final class SessionClientOptions {
  /// Builds client options.
  SessionClientOptions({
    required this.catalogVersion,
    this.clock = const SystemSessionClock(),
    this.enableAutoRefresh = true,
    this.refreshBeforeExpiration = const Duration(
      minutes: SessionLimits.refreshBeforeExpirationMinutes,
    ),
    this.idleTimeout = const Duration(
      seconds: SessionLimits.idleTimeoutSeconds,
    ),
    this.keepAliveInterval = const Duration(
      seconds: SessionLimits.keepAliveIntervalSeconds,
    ),
  });

  /// The clock the refresh schedule uses.
  final SessionClock clock;

  /// Whether the client sends `REFRESH` by itself. Default true (appendix A `enableAutoRefresh`).
  final bool enableAutoRefresh;

  /// The margin of OT-SES-258, default five minutes.
  final Duration refreshBeforeExpiration;

  /// The client's WebTransport idle timeout (OT-SES-021). The default, floor and ceiling are the
  /// server's: thirty seconds, thirty seconds and one hour. Any other value throws before a
  /// session is opened. This slice has no transport binding; the value is carried for the native
  /// binding to apply.
  final Duration idleTimeout;

  /// The client's WebTransport keep-alive interval (OT-SES-021). A client that controls its QUIC
  /// stack sends the same traffic as the server. The default is ten seconds, the minimum one
  /// second and the maximum ten seconds. This slice has no transport binding; the value is
  /// carried for the native binding to apply.
  final Duration keepAliveInterval;

  /// The catalog version the client writes in `HELLO`.
  final String catalogVersion;

  /// Throws when [idleTimeout] or [keepAliveInterval] is outside OT-SES-021.
  void validate() {
    if (idleTimeout <
            const Duration(seconds: SessionLimits.idleTimeoutFloorSeconds) ||
        idleTimeout >
            const Duration(
              hours: SessionLimits.maximumCredentialLifetimeHours,
            )) {
      throw ArgumentError.value(
        idleTimeout,
        'idleTimeout',
        'idleTimeout is at least 30 seconds and at most one hour (OT-SES-021).',
      );
    }
    if (keepAliveInterval <
            const Duration(
              seconds: SessionLimits.keepAliveIntervalMinimumSeconds,
            ) ||
        keepAliveInterval >
            const Duration(
              seconds: SessionLimits.keepAliveIntervalMaximumSeconds,
            )) {
      throw ArgumentError.value(
        keepAliveInterval,
        'keepAliveInterval',
        'keepAliveInterval is at least 1 second and at most 10 seconds (OT-SES-021).',
      );
    }
  }
}
