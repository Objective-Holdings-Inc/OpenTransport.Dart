// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/session.dart';

/// The WebSocket close code of a session close (spec/session.md section 4.7): 1000 for `done`, and
/// 4000 plus the session code for the others.
int webSocketCloseCode(SessionCloseCode code) =>
    code == SessionCloseCode.done ? 1000 : 4000 + code.wire;

/// Maps a WebSocket close onto a session close code (OT-SES-240, OT-SES-242, OT-SES-941).
///
/// A close with no status code (a null [code]: a close frame with no payload, or a connection that
/// ended with no close frame) is not a session close and is `going-away`. 1000 with the reason `done`
/// is `done`; 4001 to 4009 with the code's name as the reason is that code. Every other code, a code
/// of the table with another reason, and the codes RFC 6455 keeps off the wire (1005, 1006, 1015) are
/// `protocol-violation`.
SessionCloseCode mapWebSocketClose(int? code, String reason) {
  if (code == null) {
    return SessionCloseCode.goingAway;
  }
  for (final candidate in SessionCloseCode.values) {
    if (webSocketCloseCode(candidate) == code && candidate.reason == reason) {
      return candidate;
    }
  }
  return SessionCloseCode.protocolViolation;
}
