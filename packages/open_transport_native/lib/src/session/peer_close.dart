// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

/// Maps a peer-close payload onto a session close code (OT-SES-242).
///
/// Byte 0 is `0` when the connection ended with no capsule (going-away). Byte 0 is `1`
/// when a capsule follows: a big-endian `u32` code and a UTF-8 reason. Code 0 with an
/// empty reason is going-away. A code whose reason is that code's name maps to the code.
/// Anything else, including a reason that is not UTF-8, is protocol-violation.
SessionCloseCode mapPeerClose(Uint8List? payload) {
  if (payload == null || payload.isEmpty || payload[0] == 0) {
    return SessionCloseCode.goingAway;
  }
  if (payload[0] != 1 || payload.length < 5) {
    return SessionCloseCode.protocolViolation;
  }
  final code = ByteData.sublistView(payload).getUint32(1);
  final String reason;
  try {
    reason = utf8.decode(Uint8List.sublistView(payload, 5));
  } on FormatException {
    return SessionCloseCode.protocolViolation;
  }
  if (code == 0 && reason.isEmpty) {
    return SessionCloseCode.goingAway;
  }
  if (code <= SessionCloseCode.subjectChanged.wire) {
    for (final candidate in SessionCloseCode.values) {
      if (candidate.wire == code && candidate.reason == reason) {
        return candidate;
      }
    }
  }
  return SessionCloseCode.protocolViolation;
}
