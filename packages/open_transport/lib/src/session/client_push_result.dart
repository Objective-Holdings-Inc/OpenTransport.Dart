import 'dart:typed_data';

import '../serialization/wire_reason.dart';
import 'session_codec_kind.dart';

/// What happened to a server-to-client call that `SessionServer.push` was given (OT-SES-611, OT-SES-613).
enum ClientPushResult {
  /// The call is queued on the open client channel of its hub, and goes out in the order it was sent.
  queued,

  /// The call cannot be written at all: its value was refused by the writer, or the `PUSH` is above the message limit. It
  /// is never queued.
  refused,

  /// The hub has no open client channel that takes calls: none is open, its `END` was not read yet (a call sent before
  /// that moment is not a call of the channel), it ended, the hub ended it, or its queue reached a limit (the channel then
  /// ends with `PROBLEM` 503 `client-too-slow` after the calls already queued). The call is not queued.
  closed,
}

/// Writes the value of a `push` operation in [codec]: it hands the encoded bytes to [take] and returns the reason the
/// value was refused, or [WireReason.none].
typedef ClientPushWrite = WireReason Function(
  SessionCodecKind codec,
  void Function(Uint8List value) take,
);
