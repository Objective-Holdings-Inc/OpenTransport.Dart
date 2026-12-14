// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The session codec named by the protocol token (OT-SES-011).
enum SessionCodecKind {
  /// `opentransport.1.msgpack`.
  messagePack,

  /// `opentransport.1.json`.
  json,
}
