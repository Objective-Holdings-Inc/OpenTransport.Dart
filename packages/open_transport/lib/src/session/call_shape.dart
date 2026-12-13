// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The operation shapes of spec/session.md section 5.3.
enum CallShape {
  /// A unary call.
  unary,

  /// A server stream.
  serverStream,

  /// A client stream.
  clientStream,

  /// A duplex call, a record hub's `Open` included.
  duplex,

  /// A `push` operation; an `OPEN` of it is 405 (OT-SES-310).
  push,

  /// A hub's client channel, key `<hub path>/client`.
  clientChannel,
}
