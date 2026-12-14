// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The catalog version grammar of OT-SES-111 and the major comparison of OT-SES-210.
abstract final class CatalogVersion {
  /// Whether [version] matches `^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$`.
  static bool isWellFormed(String version) {
    final dot = version.indexOf('.');
    if (dot <= 0 ||
        dot == version.length - 1 ||
        version.indexOf('.', dot + 1) >= 0) {
      return false;
    }
    return _isComponent(version.substring(0, dot)) &&
        _isComponent(version.substring(dot + 1));
  }

  /// The major of a well-formed version, or -1.
  static int major(String version) {
    if (!isWellFormed(version)) {
      return -1;
    }
    return int.parse(version.substring(0, version.indexOf('.')));
  }

  static bool _isComponent(String text) {
    if (text.isEmpty) {
      return false;
    }
    if (text.codeUnitAt(0) == 0x30) {
      return text.length == 1;
    }
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c < 0x30 || c > 0x39) {
        return false;
      }
    }
    return true;
  }
}

/// The `Hello` protocol object: catalog `info.version` (OT-SES-210).
final class Hello {
  /// Builds a hello whose [version] must match OT-SES-111 to be well-formed.
  const Hello(this.version);

  /// The catalog version.
  final String version;

  /// Whether [version] matches OT-SES-111.
  bool get isVersionWellFormed => CatalogVersion.isWellFormed(version);

  /// The major of a well-formed version, or -1.
  int get major => CatalogVersion.major(version);
}
