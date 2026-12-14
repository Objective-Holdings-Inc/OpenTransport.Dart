// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The session close codes of spec/session.md section 4.7 (OT-SES-240).
enum SessionCloseCode {
  /// `done` (0).
  done(0, 'done'),

  /// `protocol-violation` (1).
  protocolViolation(1, 'protocol-violation'),

  /// `version-mismatch` (2).
  versionMismatch(2, 'version-mismatch'),

  /// `unauthenticated` (3).
  unauthenticated(3, 'unauthenticated'),

  /// `auth-expired` (4).
  authExpired(4, 'auth-expired'),

  /// `going-away` (5).
  goingAway(5, 'going-away'),

  /// `handshake-timeout` (6).
  handshakeTimeout(6, 'handshake-timeout'),

  /// `overloaded` (7).
  overloaded(7, 'overloaded'),

  /// `internal-error` (8).
  internalError(8, 'internal-error'),

  /// `subject-changed` (9).
  subjectChanged(9, 'subject-changed');

  /// The wire code and the ASCII reason of OT-SES-240.
  const SessionCloseCode(this.wire, this.reason);

  /// The WebTransport close code, one byte.
  final int wire;

  /// The ASCII reason of the code, such as `protocol-violation`.
  final String reason;

  /// Whether [wire] is a code of the table (0 through 9).
  static bool isDefined(int wire) => wire >= 0 && wire <= 9;

  /// The name of a value the table does not hold is `protocol-violation` (OT-SES-242).
  static String reasonOf(int wire) {
    for (final code in values) {
      if (code.wire == wire) {
        return code.reason;
      }
    }
    return SessionCloseCode.protocolViolation.reason;
  }
}
