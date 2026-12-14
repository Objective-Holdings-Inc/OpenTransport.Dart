// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The frame-layer refusal reasons of spec/session.md section 16.
///
/// A reader reports the first fault of OT-SES-106.
enum FrameReason {
  /// The read or write succeeded.
  none('none'),

  /// `non-shortest`: a QUIC varint longer than the shortest form that holds it (OT-SES-100).
  nonShortest('non-shortest'),

  /// `under-read`: the input ends inside the type, length or payload (OT-SES-102).
  underRead('under-read'),

  /// `frame-too-large`: the length is above the frame's limit, judged before the payload is buffered (OT-SES-101).
  frameTooLarge('frame-too-large'),

  /// `frame-length`: `END` or `DRAIN` with a non-zero length, `RESET` with a length other than 1, or bytes after a WebSocket frame (OT-SES-103, OT-SES-900).
  frameLength('frame-length'),

  /// `unknown-frame`: a type byte section 3.2 does not define (OT-SES-104).
  unknownFrame('unknown-frame'),

  /// `frame-order`: a type this transport does not carry, such as `RESET` on WebTransport (OT-SES-105).
  frameOrder('frame-order');

  /// The code as the vector files spell it.
  const FrameReason(this.code);

  /// The reason code, such as `non-shortest`.
  final String code;
}
