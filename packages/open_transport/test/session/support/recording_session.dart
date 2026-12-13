// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'forwarding_session.dart';

/// A [DuplexSession] that records, per operation stream it opens, the frame types written and each
/// `finish`, in order: `OPEN`, `END`, `finish` (OT-SES-330).
final class RecordingSession extends ForwardingDuplexSession {
  /// Wraps the session the client would use.
  RecordingSession(super.inner);

  /// One event list per stream from [openStream], in opening order.
  final List<List<String>> streams = [];

  @override
  Future<DuplexStream> openStream() async {
    final events = <String>[];
    streams.add(events);
    return _RecordingStream(await super.openStream(), events);
  }
}

final class _RecordingStream extends ForwardingDuplexStream {
  _RecordingStream(super.inner, this._events);

  final List<String> _events;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    _events.add(FrameType.values.firstWhere((t) => t.wire == frame[0]).name);
    return super.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<void> finish() {
    _events.add('finish');
    return super.finish();
  }

  @override
  Future<void> reset(StreamResetCode code) {
    _events.add('reset');
    return super.reset(code);
  }
}
