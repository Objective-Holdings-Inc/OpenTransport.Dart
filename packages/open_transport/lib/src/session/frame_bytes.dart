// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import '../serialization/wire_reason.dart';
import 'frame_codec.dart';
import 'frame_type.dart';
import 'session_codec_kind.dart';
import 'session_frame.dart';

/// Encodes one frame into a buffer the duplex stream writes as one message.
abstract final class FrameBytes {
  /// Encodes [frame] as type, shortest length, payload.
  static Uint8List encode(SessionFrame frame) => FrameCodec.write(frame);

  /// Encodes a payload of [type] written by [write].
  static Uint8List encodePayload(
    FrameType type,
    SessionCodecKind codec,
    WireReason Function(void Function(Uint8List bytes) take) write,
  ) {
    Uint8List? payload;
    final reason = write((bytes) {
      payload = bytes;
    });
    if (reason != WireReason.none || payload == null) {
      throw StateError(
        'The payload of ${type.name} did not encode: ${reason.code}.',
      );
    }
    return encode(SessionFrame(type, payload!));
  }
}
