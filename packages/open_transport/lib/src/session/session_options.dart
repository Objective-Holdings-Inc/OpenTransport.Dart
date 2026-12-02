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
    this.drainDeadline = const Duration(seconds: 30),
    this.rejudgeDeadline = const Duration(
      seconds: SessionLimits.rejudgeDeadlineSeconds,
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

  /// After `DRAIN`, how long open streams may run before the session closes `going-away`.
  final Duration drainDeadline;

  /// The re-judge deadline of OT-SES-259, default five seconds, greater than zero and at most thirty.
  /// A value outside that range throws; the library does not cap it silently. When the deadline
  /// passes, the server resets the stream `internal-error` and writes no `PROBLEM`.
  final Duration rejudgeDeadline;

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
  });

  /// The clock the refresh schedule uses.
  final SessionClock clock;

  /// Whether the client sends `REFRESH` by itself. Default true (appendix A `enableAutoRefresh`).
  final bool enableAutoRefresh;

  /// The margin of OT-SES-258, default five minutes.
  final Duration refreshBeforeExpiration;

  /// The catalog version the client writes in `HELLO`.
  final String catalogVersion;
}
