/// The characters of the widest integer a catalog can hold, sign included: `-170141183460469231731687303715884105728`.
const int maxIntegerTokenLength = 40;

/// A JSON number that is not an integer in canonical text of at most 40 characters: it has a fraction or an exponent, it
/// is `-0`, or its token is longer than [maxIntegerTokenLength].
/// The catalog refuses it (`schema`); it is kept as text so the reader can name the pointer.
final class NonIntegerNumber {
  /// Creates the token [text].
  const NonIntegerNumber(this.text);

  /// The number as written.
  final String text;
}

/// Parses [text] as strict JSON without ever going through a `double`.
///
/// Objects are `Map<String, Object?>` in document order, arrays `List<Object?>`, strings `String`, an integer in
/// canonical text a [BigInt], any other number a [NonIntegerNumber]. A repeated object key, text that is not JSON and
/// nesting deeper than [maxDepth] throw a [FormatException].
Object? parseLosslessJson(String text, {int maxDepth = 256}) {
  final parser = _Parser(text, maxDepth);
  final value = parser.value(0);
  parser.skipSpace();
  if (!parser.atEnd) {
    throw parser.error('unexpected text after the document');
  }
  return value;
}

final RegExp _hex4 = RegExp(r'^[0-9a-fA-F]{4}$');

final class _Parser {
  _Parser(this._text, this._maxDepth);

  final String _text;
  final int _maxDepth;
  int _index = 0;

  bool get atEnd => _index >= _text.length;

  FormatException error(String message) =>
      FormatException(message, _text, _index);

  void skipSpace() {
    while (_index < _text.length) {
      final c = _text.codeUnitAt(_index);
      if (c != 0x20 && c != 0x0a && c != 0x0d && c != 0x09) {
        return;
      }
      _index++;
    }
  }

  Object? value(int depth) {
    skipSpace();
    if (atEnd) {
      throw error('a value was expected');
    }
    if (depth > _maxDepth) {
      throw error('nested deeper than $_maxDepth levels');
    }
    final c = _text.codeUnitAt(_index);
    switch (c) {
      case 0x7b:
        return _object(depth);
      case 0x5b:
        return _array(depth);
      case 0x22:
        return _string();
      case 0x74:
        return _word('true', true);
      case 0x66:
        return _word('false', false);
      case 0x6e:
        return _word('null', null);
      default:
        return _number();
    }
  }

  Object? _word(String word, Object? result) {
    if (!_text.startsWith(word, _index)) {
      throw error('unexpected text');
    }
    _index += word.length;
    return result;
  }

  Map<String, Object?> _object(int depth) {
    _index++;
    final result = <String, Object?>{};
    skipSpace();
    if (_peek() == 0x7d) {
      _index++;
      return result;
    }
    while (true) {
      skipSpace();
      if (_peek() != 0x22) {
        throw error('an object key was expected');
      }
      final key = _string();
      if (result.containsKey(key)) {
        throw error('the key "$key" is repeated');
      }
      skipSpace();
      if (_peek() != 0x3a) {
        throw error('a : was expected');
      }
      _index++;
      result[key] = value(depth + 1);
      skipSpace();
      final next = _peek();
      _index++;
      if (next == 0x7d) {
        return result;
      }
      if (next != 0x2c) {
        throw error('a , or } was expected');
      }
    }
  }

  List<Object?> _array(int depth) {
    _index++;
    final result = <Object?>[];
    skipSpace();
    if (_peek() == 0x5d) {
      _index++;
      return result;
    }
    while (true) {
      result.add(value(depth + 1));
      skipSpace();
      final next = _peek();
      _index++;
      if (next == 0x5d) {
        return result;
      }
      if (next != 0x2c) {
        throw error('a , or ] was expected');
      }
    }
  }

  int _peek() => _index < _text.length ? _text.codeUnitAt(_index) : -1;

  String _string() {
    _index++;
    final out = StringBuffer();
    while (true) {
      if (atEnd) {
        throw error('the string is not closed');
      }
      final c = _text.codeUnitAt(_index++);
      if (c == 0x22) {
        return out.toString();
      }
      if (c < 0x20) {
        throw error('a control character in a string');
      }
      if (c != 0x5c) {
        out.writeCharCode(c);
        continue;
      }
      if (atEnd) {
        throw error('the string is not closed');
      }
      final e = _text.codeUnitAt(_index++);
      switch (e) {
        case 0x22 || 0x5c || 0x2f:
          out.writeCharCode(e);
        case 0x62:
          out.writeCharCode(0x08);
        case 0x66:
          out.writeCharCode(0x0c);
        case 0x6e:
          out.writeCharCode(0x0a);
        case 0x72:
          out.writeCharCode(0x0d);
        case 0x74:
          out.writeCharCode(0x09);
        case 0x75:
          if (_index + 4 > _text.length) {
            throw error('a \\u escape needs four hex digits');
          }
          final digits = _text.substring(_index, _index + 4);
          final unit = _hex4.hasMatch(digits)
              ? int.parse(digits, radix: 16)
              : null;
          if (unit == null) {
            throw error('a \\u escape needs four hex digits');
          }
          _index += 4;
          out.writeCharCode(unit);
        default:
          throw error('an unknown escape');
      }
    }
  }

  Object _number() {
    final start = _index;
    if (_peek() == 0x2d) {
      _index++;
    }
    final firstDigit = _peek();
    if (firstDigit == 0x30) {
      _index++;
    } else if (firstDigit >= 0x31 && firstDigit <= 0x39) {
      _digits();
    } else {
      throw error('a value was expected');
    }
    var integer = true;
    if (_peek() == 0x2e) {
      integer = false;
      _index++;
      if (_digits() == 0) {
        throw error('a fraction needs digits');
      }
    }
    if (_peek() == 0x65 || _peek() == 0x45) {
      integer = false;
      _index++;
      if (_peek() == 0x2b || _peek() == 0x2d) {
        _index++;
      }
      if (_digits() == 0) {
        throw error('an exponent needs digits');
      }
    }
    final token = _text.substring(start, _index);
    // A token of more than 40 characters has no legal value (the widest is the minimum of an `int128`), so it is refused
    // as it stands and never handed to `BigInt.parse`, whose time grows with the square of the length (catalog.md
    // section 1).
    return integer && token != '-0' && token.length <= maxIntegerTokenLength
        ? BigInt.parse(token)
        : NonIntegerNumber(token);
  }

  int _digits() {
    final start = _index;
    while (_peek() >= 0x30 && _peek() <= 0x39) {
      _index++;
    }
    return _index - start;
  }
}
