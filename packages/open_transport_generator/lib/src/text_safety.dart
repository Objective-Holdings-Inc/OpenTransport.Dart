// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Catalog free text (the title, a description, an obsolete message) is data. It is written into comments and printed to a
// terminal, so it is checked once, here: what could hide code from a reader or drive a terminal is refused, and every
// line terminator that Dart or a terminal knows ends a line.

/// The line terminators of Dart's scanner and of Unicode text: `\r\n` is one, the others are one each.
final RegExp lineTerminators = RegExp(
  '\r\n|[\r\n${String.fromCharCodes([0x85, 0x2028, 0x2029])}]',
);

/// Why [text] is no valid free text (`catalog.md` OT-CAT-011), or null: longer than [maxUnits] UTF-16 code units, or
/// holding a character that must not be in it. [singleLine] text refuses the line feed as well.
///
/// Refused, as the spec lists them (Unicode 17.0): every control character (Cc) but the line feed and the tab, so also
/// CR, NUL, ESC, DEL and U+0085; U+2028 and U+2029; the format characters (Cf); private-use code points; the
/// noncharacters; a lone surrogate. Unassigned code points are not refused. Only the first fault is named.
String? invalidText(
  String text, {
  required int maxUnits,
  bool singleLine = false,
  bool allowTab = true,
}) {
  if (text.length > maxUnits) {
    return 'it has ${text.length} UTF-16 code units, more than $maxUnits';
  }
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    var code = unit;
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xdc00 &&
          units[i + 1] <= 0xdfff) {
        code = 0x10000 + ((unit - 0xd800) << 10) + (units[i + 1] - 0xdc00);
        i++;
      } else {
        return 'it has a lone surrogate';
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return 'it has a lone surrogate';
    }
    if (_forbidden(code) ||
        (singleLine && code == 0x0a) ||
        (!allowTab && code == 0x09)) {
      return 'it has the character U+${code.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    }
  }
  return null;
}

/// Whether [text] holds a surrogate code unit that has no partner.
bool hasLoneSurrogate(String text) {
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xdc00 &&
          units[i + 1] <= 0xdfff) {
        i++;
      } else {
        return true;
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return true;
    }
  }
  return false;
}

bool _forbidden(int c) {
  if (c < 0x20) {
    return c != 0x09 && c != 0x0a;
  }
  return (c >= 0x7f && c <= 0x9f) ||
      c == 0x2028 ||
      c == 0x2029 ||
      c == 0xad ||
      (c >= 0x600 && c <= 0x605) ||
      c == 0x61c ||
      c == 0x6dd ||
      c == 0x70f ||
      (c >= 0x890 && c <= 0x891) ||
      c == 0x8e2 ||
      c == 0x180e ||
      (c >= 0x200b && c <= 0x200f) ||
      (c >= 0x202a && c <= 0x202e) ||
      (c >= 0x2060 && c <= 0x2064) ||
      (c >= 0x2066 && c <= 0x206f) ||
      c == 0xfeff ||
      (c >= 0xfff9 && c <= 0xfffb) ||
      c == 0x110bd ||
      c == 0x110cd ||
      (c >= 0x13430 && c <= 0x1343f) ||
      (c >= 0x1bca0 && c <= 0x1bca3) ||
      (c >= 0x1d173 && c <= 0x1d17a) ||
      c == 0xe0001 ||
      (c >= 0xe0020 && c <= 0xe007f) ||
      (c >= 0xe000 && c <= 0xf8ff) ||
      (c >= 0xf0000 && c <= 0xffffd) ||
      (c >= 0x100000 && c <= 0x10fffd) ||
      (c >= 0xfdd0 && c <= 0xfdef) ||
      (c & 0xfffe) == 0xfffe;
}

/// [text] split into lines at every line terminator.
List<String> linesOf(String text) => text.split(lineTerminators);

/// [text] on one line for a message or a one-line comment: the line terminators and every other control character
/// are written as escapes, so nothing in it can move a cursor, change a colour or end a comment.
String visible(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    switch (rune) {
      case 0x0a:
        out.write(r'\n');
      case 0x0d:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      case 0x5c:
        out.write(r'\\');
      default:
        if (_forbidden(rune) ||
            rune == 0x85 ||
            rune == 0x2028 ||
            rune == 0x2029) {
          out.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
        } else if (rune >= 0xd800 && rune <= 0xdfff) {
          out.write('\\u${rune.toRadixString(16)}');
        } else {
          out.writeCharCode(rune);
        }
    }
  }
  return out.toString();
}

/// A Dart single-quoted string literal of [text]: backslash, quote, dollar and every control character escaped.
String dartString(String text) {
  final out = StringBuffer("'");
  for (final rune in text.runes) {
    switch (rune) {
      case 0x27:
        out.write(r"\'");
      case 0x5c:
        out.write(r'\\');
      case 0x24:
        out.write(r'\$');
      case 0x0a:
        out.write(r'\n');
      case 0x0d:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      default:
        if (rune < 0x20 ||
            rune == 0x7f ||
            (rune >= 0x80 && rune <= 0x9f) ||
            rune == 0x2028 ||
            rune == 0x2029) {
          out.write('\\u{${rune.toRadixString(16)}}');
        } else {
          out.writeCharCode(rune);
        }
    }
  }
  return (out..write("'")).toString();
}

/// [text] as the text of a doc comment line: angle brackets and square brackets are escaped, so the line is no HTML and
/// no reference, and an `@` that starts a Dartdoc directive (`{@template}`, `@nodoc`) is written as `&#64;`.
String docEscape(String text) => text
    .replaceAll(r'\', r'\\')
    .replaceAll('<', r'\<')
    .replaceAll('>', r'\>')
    .replaceAll('[', r'\[')
    .replaceAll(']', r'\]')
    .replaceAllMapped(RegExp(r'(^\s*|\{)@'), (m) => '${m[1]}&#64;');
