// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/session.dart';

import 'browser_transport.dart';

/// Maps a browser close onto a session close code (OT-SES-242).
///
/// Code 0 with an empty reason is `going-away`. A code whose reason is that
/// code's name maps to the code. Anything else is `protocol-violation`.
SessionCloseCode mapBrowserClose(BrowserCloseInfo info) {
  if (info.closeCode == 0 && info.reason.isEmpty) {
    return SessionCloseCode.goingAway;
  }
  if (info.closeCode <= SessionCloseCode.subjectChanged.wire) {
    for (final candidate in SessionCloseCode.values) {
      if (candidate.wire == info.closeCode && candidate.reason == info.reason) {
        return candidate;
      }
    }
  }
  return SessionCloseCode.protocolViolation;
}
