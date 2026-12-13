// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Thrown when a session handshake, read or refresh is cancelled.
final class SessionCancelled implements Exception {
  /// Creates a cancellation.
  const SessionCancelled();

  @override
  String toString() => 'SessionCancelled';
}
