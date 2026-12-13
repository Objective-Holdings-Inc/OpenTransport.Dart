// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The session transports of OT-CAT-061.
///
/// The WebTransport binding itself is a later slice; this names the rules that differ.
enum SessionTransportKind {
  /// WebTransport: bidirectional client-opened streams, no `RESET` frame.
  webTransport,

  /// WebSocket fallback: stream id plus one frame per message, `RESET` allowed.
  webSocket,
}
