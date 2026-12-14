// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'utf8_text.dart';
import 'wire_exception.dart';
import 'wire_reason.dart';

/// The longest text of a `uri` in UTF-8 bytes (OT-WIRE-421).
const int maxUriTextBytes = 8192;

/// A `uri` value: the text as it is on the wire, beside the `dart:core` [Uri] built from it.
///
/// The text is an absolute URI with an authority, the narrowed RFC 3986 grammar of `number-text.md` section 9
/// (OT-WIRE-420): `scheme://host[:port]` and a path, a query and a fragment, ASCII only, at most 8,192 bytes,
/// a scheme of 2 to 64 characters, a hostname or a bracketed IPv6 address as the host, no user name, and none
/// of the schemes `data`, `file`, `mailto`, `net.pipe`, `news`, `uuid` and `vsmacros` in any case.
///
/// [Uri.parse] accepts a space and normalizes (`HTTP://EXAMPLE.com/a%7e` becomes `http://example.com/a~`, a
/// default port is dropped), so [Uri.toString] is never the text of the value. The text is the value (OT-WIRE-422):
/// it is what a reader returns and what a writer writes, and two values are equal when their texts are equal byte
/// for byte, which is not the equality of [Uri]. A value is built only from a text of the grammar, so every
/// `UriValue` can be written.
///
/// The check is of syntax only. A consumer that follows, fetches or redirects to a value parses [text] with its
/// own parser, then allow-lists the scheme and the host of that parse (OT-WIRE-420); [uri] is a parse for that,
/// and it never says that a text is safe to open.
final class UriValue {
  const UriValue._(this.text, this.uri);

  /// The value of [text], or a [WireException] with the reason a writer refuses it for (OT-WIRE-422):
  /// `unpaired-surrogate` for a UTF-16 text that holds one, then `too-long` for a text of more than 8,192
  /// UTF-8 bytes, then `non-canonical-text` for a text outside the grammar. Nothing is percent-encoded,
  /// normalized or repaired.
  factory UriValue.parse(String text) {
    final bytes = utf8LengthOf(text);
    if (bytes < 0) {
      throw const WireException(
        WireReason.unpairedSurrogate,
        'a uri text with an unpaired surrogate',
      );
    }
    if (bytes > maxUriTextBytes) {
      throw WireException(
        WireReason.tooLong,
        'a uri text of $bytes bytes, the bound is $maxUriTextBytes',
      );
    }
    return uriValueOfText(text) ??
        (throw WireException(
          WireReason.nonCanonicalText,
          'not the text of a uri (OT-WIRE-420), ${text.length} characters',
        ));
  }

  /// The text of the value, exactly as it was read or built; never normalized.
  final String text;

  /// [text] parsed by [Uri.parse], which is built once the grammar has accepted the text, without a guard: every text
  /// of the grammar parses (the evidence of point P82, `tools/UriHoldCheck`, and `uri_value_test.dart` on this SDK),
  /// and a text that did not would be a defect of the specification to report (OT-WIRE-422), not a text to refuse here
  /// with another reason. It is normalized (its case, its default port and its percent-encodings are not
  /// those of [text]), so it is never written and never compared.
  final Uri uri;

  @override
  bool operator ==(Object other) => other is UriValue && other.text == text;

  @override
  int get hashCode => text.hashCode;

  /// The text of the value.
  @override
  String toString() => text;
}

/// The value of [text] when it is in the grammar, else null. The readers' path: the caller has judged the bound
/// in bytes and the UTF-8 (a text with a non-ASCII character is outside the grammar, so it is null here).
UriValue? uriValueOfText(String text) =>
    _isUriText(text) ? UriValue._(text, Uri.parse(text)) : null;

/// The schemes that a platform parses specially and then cannot hold (OT-WIRE-420, point P82).
const List<String> _excludedSchemes = [
  'data',
  'file',
  'mailto',
  'net.pipe',
  'news',
  'uuid',
  'vsmacros',
];

/// The longest scheme: a limit of the grammar, no scheme needs more.
const int _maxScheme = 64;

/// Whether [text] is the production `uri` of `number-text.md` section 9: `scheme "://" authority path-abempty
/// [ "?" query ] [ "#" fragment ]`. The bound in bytes is the caller's.
bool _isUriText(String text) {
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c < 0x21 || c > 0x7e) {
      return false;
    }
  }
  final colon = text.indexOf(':');
  if (colon <= 0 ||
      !_isScheme(text.substring(0, colon)) ||
      !text.startsWith('://', colon)) {
    return false;
  }
  var rest = text.substring(colon + 3);
  final hash = rest.indexOf('#');
  if (hash >= 0) {
    if (!_run(rest.substring(hash + 1), _isQueryChar)) {
      return false;
    }
    rest = rest.substring(0, hash);
  }
  final question = rest.indexOf('?');
  if (question >= 0) {
    if (!_run(rest.substring(question + 1), _isQueryChar)) {
      return false;
    }
    rest = rest.substring(0, question);
  }
  final slash = rest.indexOf('/');
  final authority = slash < 0 ? rest : rest.substring(0, slash);
  final path = slash < 0 ? '' : rest.substring(slash);
  return _isAuthority(authority) && _run(path, _isPathChar);
}

/// A scheme of 2 to 64 characters, a letter then letters, digits, `+`, `-` or `.`, and none of [_excludedSchemes].
bool _isScheme(String scheme) {
  if (scheme.length < 2 ||
      scheme.length > _maxScheme ||
      !_isAlpha(scheme.codeUnitAt(0))) {
    return false;
  }
  for (var i = 0; i < scheme.length; i++) {
    final c = scheme.codeUnitAt(i);
    if (!(_isAlpha(c) || _isDigit(c) || c == 0x2b || c == 0x2d || c == 0x2e)) {
      return false;
    }
  }
  final lower = scheme.toLowerCase();
  return !_excludedSchemes.contains(lower);
}

/// `authority = host [ ":" port ]`, with no user name; a host is an IPv6 literal in brackets or a hostname.
bool _isAuthority(String authority) {
  if (authority.startsWith('[')) {
    final close = authority.indexOf(']');
    if (close < 0 || !_isIpv6(authority.substring(1, close))) {
      return false;
    }
    final after = authority.substring(close + 1);
    return after.isEmpty ||
        (after.startsWith(':') && _isPort(after.substring(1)));
  }
  final portColon = authority.indexOf(':');
  return portColon < 0
      ? _isHostName(authority)
      : _isHostName(authority.substring(0, portColon)) &&
            _isPort(authority.substring(portColon + 1));
}

/// One digit or more, the value 0 to 65535; leading zeros are digits.
bool _isPort(String port) {
  if (port.isEmpty) {
    return false;
  }
  for (var i = 0; i < port.length; i++) {
    if (!_isDigit(port.codeUnitAt(i))) {
      return false;
    }
  }
  var start = 0;
  while (start < port.length && port.codeUnitAt(start) == 0x30) {
    start++;
  }
  final significant = port.substring(start);
  return significant.length < 5 ||
      (significant.length == 5 && significant.compareTo('65535') <= 0);
}

/// `hostname = label *( "." label )`, at most 253 bytes; a label is 1 to 63 letters, digits and `-`, and neither
/// starts nor ends with `-`.
bool _isHostName(String host) {
  if (host.isEmpty || host.length > 253) {
    return false;
  }
  for (final label in host.split('.')) {
    if (label.isEmpty ||
        label.length > 63 ||
        label.startsWith('-') ||
        label.endsWith('-')) {
      return false;
    }
    for (var i = 0; i < label.length; i++) {
      final c = label.codeUnitAt(i);
      if (!(_isAlpha(c) || _isDigit(c) || c == 0x2d)) {
        return false;
      }
    }
  }
  return true;
}

/// The alternatives of `ipv6address` say: eight groups of 16 bits without `::`, or at most seven with it, the
/// last two groups being an `ipv4address` when the text ends with one.
bool _isIpv6(String text) {
  final compressed = text.indexOf('::');
  if (compressed >= 0 && text.indexOf('::', compressed + 1) >= 0) {
    return false;
  }
  if (compressed < 0) {
    return _groups(text, allowIpv4: true) == 8;
  }
  final left = _groups(text.substring(0, compressed), allowIpv4: false);
  final right = _groups(text.substring(compressed + 2), allowIpv4: true);
  return left >= 0 && right >= 0 && left + right <= 7;
}

/// The number of 16-bit groups of a colon-separated [text] (an `ipv4address` ends it and counts 2), or -1.
int _groups(String text, {required bool allowIpv4}) {
  if (text.isEmpty) {
    return 0;
  }
  final parts = text.split(':');
  var count = 0;
  for (var i = 0; i < parts.length; i++) {
    if (allowIpv4 && i == parts.length - 1 && parts[i].contains('.')) {
      if (!_isIpv4(parts[i])) {
        return -1;
      }
      count += 2;
    } else if (_isGroup(parts[i])) {
      count++;
    } else {
      return -1;
    }
  }
  return count;
}

bool _isGroup(String text) {
  if (text.isEmpty || text.length > 4) {
    return false;
  }
  for (var i = 0; i < text.length; i++) {
    if (!_isHex(text.codeUnitAt(i))) {
      return false;
    }
  }
  return true;
}

/// Four decimal octets of 0 to 255 without a leading zero (`dec-octet`).
bool _isIpv4(String text) {
  final parts = text.split('.');
  if (parts.length != 4) {
    return false;
  }
  for (final part in parts) {
    if (part.isEmpty ||
        part.length > 3 ||
        (part.length > 1 && part.startsWith('0'))) {
      return false;
    }
    var value = 0;
    for (var i = 0; i < part.length; i++) {
      final c = part.codeUnitAt(i);
      if (!_isDigit(c)) {
        return false;
      }
      value = value * 10 + (c - 0x30);
    }
    if (value > 255) {
      return false;
    }
  }
  return true;
}

/// A path character: `pchar` or `/`.
bool _isPathChar(int c) => _isPChar(c) || c == 0x2f;

/// A query or fragment character: `pchar`, `/` or `?`.
bool _isQueryChar(int c) => _isPChar(c) || c == 0x2f || c == 0x3f;

bool _isPChar(int c) =>
    _isUnreserved(c) || _isSubDelim(c) || c == 0x3a || c == 0x40;

/// Whether every character of [text] is in the set, or is a `pct-encoded`: `%` and two hex digits of either case.
bool _run(String text, bool Function(int) allowed) {
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x25) {
      if (i + 2 >= text.length ||
          !_isHex(text.codeUnitAt(i + 1)) ||
          !_isHex(text.codeUnitAt(i + 2))) {
        return false;
      }
      i += 2;
    } else if (!allowed(c)) {
      return false;
    }
  }
  return true;
}

bool _isUnreserved(int c) =>
    _isAlpha(c) ||
    _isDigit(c) ||
    c == 0x2d ||
    c == 0x2e ||
    c == 0x5f ||
    c == 0x7e;

/// `! $ & ' ( ) * + , ; =`
bool _isSubDelim(int c) =>
    c == 0x21 ||
    c == 0x24 ||
    c == 0x26 ||
    c == 0x27 ||
    c == 0x28 ||
    c == 0x29 ||
    c == 0x2a ||
    c == 0x2b ||
    c == 0x2c ||
    c == 0x3b ||
    c == 0x3d;

bool _isAlpha(int c) => (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _isHex(int c) =>
    _isDigit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66);
