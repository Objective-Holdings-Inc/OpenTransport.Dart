// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'session_codec_kind.dart';

/// The protocol tokens of spec/session.md section 2.3 (OT-SES-010).
abstract final class ProtocolTokens {
  /// `opentransport.1.msgpack`.
  static const String messagePack = 'opentransport.1.msgpack';

  /// `opentransport.1.json`.
  static const String json = 'opentransport.1.json';

  /// The codec the token names, or null when the token is not of protocol 1.
  static SessionCodecKind? codecOf(String token) {
    if (token == messagePack) {
      return SessionCodecKind.messagePack;
    }
    return token == json ? SessionCodecKind.json : null;
  }

  /// The token of [codec].
  static String of(SessionCodecKind codec) =>
      codec == SessionCodecKind.json ? json : messagePack;
}
