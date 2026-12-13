// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

/// A JSON reader for the spec's catalog files in the test code: it keeps every integer exact, as a [BigInt], where
/// `dart:convert` would hold an integer beyond 2^63 as a `double` (a `uint64` enum member such as `Mask64.all` is
/// 2^64 - 1), and it runs the same on the Dart VM and on dart2wasm. An object is a `Map<String, Object?>`, an array a
/// `List<Object?>`, a string a `String`, an integer a [BigInt], a number with a fraction or an exponent a `double`.
///
/// It reads the strict grammar of RFC 8259 and refuses everything else with a [FormatException], and it refuses a key
/// written twice, which RFC 8259 only advises against. The catalog files are checked by the spec's own tools, so this is
/// the reader of their text and not a validator. The generator package has a reader of the same kind
/// (`open_transport_generator/lib/src/lossless_json.dart`); the generator depends on this package and not the other way
/// round, so this test code cannot use it, and the two keep the same strictness.
Object? parseLosslessJson(String text) {
  final reader = _Reader(text);
  final value = reader.value();
  reader.expectEnd();
  return value;
}

/// The text of a tree that [parseLosslessJson] returns (or that a test has changed in place), every [BigInt] written as
/// its digits.
String encodeLosslessJson(Object? value) {
  final out = StringBuffer();
  _write(out, value);
  return '$out';
}

void _write(StringBuffer out, Object? value) {
  switch (value) {
    case null:
      out.write('null');
    case double() when !value.isFinite:
      throw ArgumentError('no JSON form for the number $value');
    case bool() || BigInt() || double():
      out.write('$value');
    case String():
      out.write(jsonEncode(value));
    case List<Object?>():
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) {
          out.write(',');
        }
        _write(out, value[i]);
      }
      out.write(']');
    case Map<String, Object?>():
      out.write('{');
      var first = true;
      for (final entry in value.entries) {
        if (!first) {
          out.write(',');
        }
        first = false;
        out
          ..write(jsonEncode(entry.key))
          ..write(':');
        _write(out, entry.value);
      }
      out.write('}');
    default:
      throw ArgumentError('no JSON form for ${value.runtimeType}');
  }
}

final class _Reader {
  _Reader(this._text);

  final String _text;
  int _at = 0;

  void expectEnd() {
    _space();
    if (_at != _text.length) {
      _fail('text after the document');
    }
  }

  Object? value() {
    _space();
    if (_at >= _text.length) {
      _fail('the document ends where a value was expected');
    }
    switch (_text.codeUnitAt(_at)) {
      case 0x7b: // {
        return _object();
      case 0x5b: // [
        return _array();
      case 0x22: // "
        return _string();
      case 0x74: // t
        _word('true');
        return true;
      case 0x66: // f
        _word('false');
        return false;
      case 0x6e: // n
        _word('null');
        return null;
      default:
        return _number();
    }
  }

  Map<String, Object?> _object() {
    _at++;
    final map = <String, Object?>{};
    _space();
    if (_peek() == 0x7d) {
      _at++;
      return map;
    }
    while (true) {
      _space();
      if (_peek() != 0x22) {
        _fail('a key was expected');
      }
      final key = _string();
      _space();
      _expect(0x3a);
      if (map.containsKey(key)) {
        _fail('the key "$key" is written twice');
      }
      map[key] = value();
      _space();
      if (_peek() == 0x2c) {
        _at++;
        continue;
      }
      _expect(0x7d);
      return map;
    }
  }

  List<Object?> _array() {
    _at++;
    final list = <Object?>[];
    _space();
    if (_peek() == 0x5d) {
      _at++;
      return list;
    }
    while (true) {
      list.add(value());
      _space();
      if (_peek() == 0x2c) {
        _at++;
        continue;
      }
      _expect(0x5d);
      return list;
    }
  }

  String _string() {
    _at++;
    final out = StringBuffer();
    while (true) {
      if (_at >= _text.length) {
        _fail('the string is not closed');
      }
      final unit = _text.codeUnitAt(_at++);
      if (unit == 0x22) {
        return '$out';
      }
      if (unit < 0x20) {
        _fail('a control character in a string');
      }
      if (unit != 0x5c) {
        out.writeCharCode(unit);
        continue;
      }
      if (_at >= _text.length) {
        _fail('the escape is not finished');
      }
      switch (_text.codeUnitAt(_at++)) {
        case 0x22:
          out.write('"');
        case 0x5c:
          out.write(r'\');
        case 0x2f:
          out.write('/');
        case 0x62:
          out.write('\b');
        case 0x66:
          out.write('\f');
        case 0x6e:
          out.write('\n');
        case 0x72:
          out.write('\r');
        case 0x74:
          out.write('\t');
        case 0x75:
          if (_at + 4 > _text.length) {
            _fail('the \\u escape is not finished');
          }
          var code = 0;
          for (var i = 0; i < 4; i++) {
            final digit = _hexDigit(_text.codeUnitAt(_at + i));
            if (digit < 0) {
              _fail('the \\u escape is not four hex digits');
            }
            code = code * 16 + digit;
          }
          out.writeCharCode(code);
          _at += 4;
        default:
          _fail('an unknown escape');
      }
    }
  }

  Object _number() {
    final start = _at;
    if (_peek() == 0x2d) {
      _at++;
    }
    final digitsAt = _at;
    _digits();
    if (_at == digitsAt) {
      _fail('a value was expected');
    }
    if (_text.codeUnitAt(digitsAt) == 0x30 && _at - digitsAt > 1) {
      _fail('a number with a leading zero');
    }
    var integer = true;
    if (_peek() == 0x2e) {
      integer = false;
      _at++;
      final fractionAt = _at;
      _digits();
      if (_at == fractionAt) {
        _fail('a fraction without digits');
      }
    }
    if (_peek() == 0x65 || _peek() == 0x45) {
      integer = false;
      _at++;
      if (_peek() == 0x2b || _peek() == 0x2d) {
        _at++;
      }
      final exponentAt = _at;
      _digits();
      if (_at == exponentAt) {
        _fail('an exponent without digits');
      }
    }
    final text = _text.substring(start, _at);
    return integer ? BigInt.parse(text) : double.parse(text);
  }

  /// The value of the hex digit [unit], or -1 when it is none (`int.tryParse` would also take a sign).
  static int _hexDigit(int unit) {
    if (unit >= 0x30 && unit <= 0x39) {
      return unit - 0x30;
    }
    if (unit >= 0x61 && unit <= 0x66) {
      return unit - 0x61 + 10;
    }
    if (unit >= 0x41 && unit <= 0x46) {
      return unit - 0x41 + 10;
    }
    return -1;
  }

  void _digits() {
    while (_at < _text.length) {
      final unit = _text.codeUnitAt(_at);
      if (unit < 0x30 || unit > 0x39) {
        return;
      }
      _at++;
    }
  }

  void _word(String word) {
    if (!_text.startsWith(word, _at)) {
      _fail('a value was expected');
    }
    _at += word.length;
  }

  void _space() {
    while (_at < _text.length) {
      final unit = _text.codeUnitAt(_at);
      if (unit != 0x20 && unit != 0x09 && unit != 0x0a && unit != 0x0d) {
        return;
      }
      _at++;
    }
  }

  int _peek() => _at < _text.length ? _text.codeUnitAt(_at) : -1;

  void _expect(int unit) {
    if (_peek() != unit) {
      _fail('"${String.fromCharCode(unit)}" was expected');
    }
    _at++;
  }

  Never _fail(String message) =>
      throw FormatException('$message (at offset $_at)', _text, _at);
}
