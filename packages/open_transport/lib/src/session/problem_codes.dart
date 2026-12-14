import 'problem.dart';

/// The protocol problem codes of spec/session.md section 6.2.
abstract final class ProblemCodes {
  /// The type URI prefix.
  static const String typePrefix = 'https://opentransport.dev/problems/';

  /// The protocol problem codes of spec/session.md section 6.2.
  static const Set<String> _codes = {
    'invalid-data',
    'unsupported-media-type',
    'query-not-allowed',
    'token-in-url',
    'unauthenticated',
    'subject-changed',
    'forbidden',
    'unknown-operation',
    'record-not-found',
    'not-allowed',
    'client-already-open',
    'stale-credential',
    'payload-too-large',
    'validation',
    'too-many-calls',
    'internal-error',
    'client-too-slow',
    'unavailable',
  };

  /// The code of [problem] when its type is a protocol problem of section 6.2, else null: the one part of a problem that
  /// is safe in a message, because it is a name of this specification and never text of the peer (OT-SES-404).
  static String? protocolCodeOf(Problem problem) {
    final type = problem.type;
    if (!type.startsWith(typePrefix)) {
      return null;
    }
    final code = type.substring(typePrefix.length);
    return _codes.contains(code) ? code : null;
  }

  /// Builds a protocol problem whose `title` is the code and whose `type` is the prefix plus the code.
  static Problem create(
    int status,
    String code, {
    String? detail,
    List<ProblemError> errors = const [],
  }) => Problem(
    detail: detail,
    errors: errors,
    status: status,
    title: code,
    type: '$typePrefix$code',
  );

  /// 401 `unauthenticated`, `detail` null (OT-SES-221).
  static final Problem unauthenticated = create(401, 'unauthenticated');

  /// 403 `subject-changed`.
  static final Problem subjectChanged = create(403, 'subject-changed');

  /// 403 `forbidden`.
  static final Problem forbidden = create(403, 'forbidden');

  /// 409 `stale-credential`.
  static final Problem staleCredential = create(409, 'stale-credential');

  /// 429 `too-many-calls`.
  static final Problem tooManyCalls = create(429, 'too-many-calls');

  /// 404 `unknown-operation`.
  static final Problem unknownOperation = create(404, 'unknown-operation');

  /// 405 `not-allowed`.
  static final Problem notAllowed = create(405, 'not-allowed');

  /// 400 `invalid-data`.
  static final Problem invalidData = create(400, 'invalid-data');

  /// 413 `payload-too-large`.
  static final Problem payloadTooLarge = create(413, 'payload-too-large');

  /// 409 `client-already-open`.
  static final Problem clientAlreadyOpen = create(409, 'client-already-open');

  /// 503 `client-too-slow`: the queue of a client channel reached a limit (OT-SES-613).
  static final Problem clientTooSlow = create(503, 'client-too-slow');

  /// 500 `internal-error`, `detail` null (OT-SES-402).
  static final Problem internalError = create(500, 'internal-error');
}
