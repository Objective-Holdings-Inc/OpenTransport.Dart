// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import '../serialization/json_reader.dart';
import '../serialization/message_pack_reader.dart';
import '../serialization/utf8_text.dart';
import '../serialization/wire_reason.dart';
import 'session_limits.dart';

/// UTF-8 length of a token (OT-SES-111).
abstract final class ProtocolText {
  /// Whether [token] is 1 to 8,192 well-formed UTF-8 bytes (OT-SES-111).
  static bool isTokenWellFormed(String token) {
    if (token.isEmpty) {
      return false;
    }
    final length = utf8LengthOf(token);
    return length >= 1 && length <= SessionLimits.tokenUtf8Bytes;
  }

  /// Reads a string from a MessagePack reader.
  static String? readMessagePackString(MessagePackReader reader) {
    final value = reader.readString();
    return value;
  }

  /// Reads a string from a JSON reader.
  static String? readJsonString(JsonReader reader) {
    final value = reader.readString();
    return value;
  }

  /// The reader's reason when a string read failed.
  static WireReason reasonOf(WireReason current) => current;
}
