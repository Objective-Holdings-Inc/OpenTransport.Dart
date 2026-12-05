import 'refresh_policy.dart';
import 'session_clock.dart';
import 'session_limits.dart';
import 'session_principal.dart';

/// The server options of spec/session.md section 4.5 (informative) and section 12.
final class SessionOptions {
  /// Builds server options. Call [validate] before use.
  SessionOptions({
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
    this.drainDeadline = const Duration(seconds: 30),
    this.rejudgeDeadline = const Duration(
      seconds: SessionLimits.rejudgeDeadlineSeconds,
    ),
    this.refreshValidationDeadline = const Duration(
      seconds: SessionLimits.refreshValidationDeadlineSeconds,
    ),
    this.refreshPolicy = DefaultRefreshPolicy.instance,
    this.allowAnonymous = false,
    this.onCredentialRefreshed,
    this.holdAuthentication,
  });

  /// The clock the handshake, expiry and refresh rate limits use.
  final SessionClock clock;

  /// The cap of OT-SES-224, default one hour.
  final Duration maximumCredentialLifetime;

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

  /// The deadline of OT-SES-261 for the credential validation of one `REFRESH` (check 2 of
  /// OT-SES-252) and the refresh policy (check 5), counted from the start of the validation,
  /// default ten seconds, greater than zero and at most thirty. A value outside that range throws;
  /// the library does not cap it silently. When the deadline passes, or the validator or the policy
  /// throws, the session closes `internal-error` and writes no `PROBLEM`.
  ///
  /// A validator that yields is cut off at the deadline. A validator or a policy that blocks its
  /// caller synchronously cannot be interrupted on one isolate (the policy is synchronous, see
  /// OpenTransport.Dart issue 62), so the session is held until it returns; its answer is then
  /// discarded because the deadline has passed, and the session closes `internal-error`.
  final Duration refreshValidationDeadline;

  /// Check 5 of OT-SES-252.
  final RefreshPolicy refreshPolicy;

  /// When true, a null `AUTHENTICATE` token is accepted as anonymous (OT-SES-226).
  ///
  /// This slice defaults to false and refuses a null token as a bad token.
  final bool allowAnonymous;

  /// Raised after an accepted `REFRESH` (informative `onCredentialRefreshed`).
  final void Function(SessionPrincipal principal)? onCredentialRefreshed;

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
    if (maximumCredentialLifetime <= Duration.zero) {
      throw ArgumentError.value(
        maximumCredentialLifetime,
        'maximumCredentialLifetime',
        'must be greater than zero',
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
