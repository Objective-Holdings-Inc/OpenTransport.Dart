// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Status words of the native completion message (`native/src/lib.rs`).
///
/// A completion is `request`, `handle`, `status`, then payload bytes.
abstract final class NativeStatus {
  /// The call succeeded.
  static const int ok = 0;

  /// A read reached a clean end of the stream.
  static const int end = 1;

  /// The session ended. The payload is a peer-close record.
  static const int peerClose = 2;

  /// An in-flight read or write was abandoned.
  static const int cancelled = 3;

  /// The peer reset or stopped the stream. The handle is the application code, or -1.
  static const int reset = 4;

  /// The connection was lost. This is not itself a close code.
  static const int sessionLost = 5;

  /// The call failed. The payload is a UTF-8 message.
  static const int error = -1;

  /// The CONNECT was refused. The handle is the HTTP status.
  static const int rejected = -2;
}
