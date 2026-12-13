// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The `json` kind on JSON (OT-WIRE-540, OT-WIRE-541, OT-WIRE-600, OT-WIRE-604): an immutable tree, keys
// in ascending order of their UTF-8 bytes, an integer or a binary64 number, the depth limit of 64.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

({JsonValue? value, WireReason reason}) _read(String text) {
  final reader = JsonReader(_bytes(text));
  final value = reader.readJsonValue();
  if (value == null) {
    return (value: null, reason: reader.reason);
  }
  final reason = reader.finish();
  return reason == WireReason.none
      ? (value: value, reason: reason)
      : (value: null, reason: reason);
}

String _written(JsonValue value) {
  final writer = JsonWriter();
  expect(writer.writeJsonValue(value), WireReason.none);
  return writer.toText();
}

WireReason _writeRefusal(JsonValue value) {
  final writer = JsonWriter();
  final reason = writer.writeJsonValue(value);
  expect(writer.length, 0, reason: 'a refusal writes nothing');
  return reason;
}

JsonValue _arrays(int levels, [JsonValue? leaf]) {
  var inner = leaf == null ? JsonArray(const []) : JsonArray([leaf]);
  for (var i = 1; i < levels; i++) {
    inner = JsonArray([inner]);
  }
  return inner;
}

void main() {
  group('writes', () {
    test('every node as its one text', () {
      expect(_written(JsonNull.instance), 'null');
      expect(_written(const JsonBoolean(true)), 'true');
      expect(_written(const JsonBoolean(false)), 'false');
      expect(_written(const JsonInteger(-5)), '-5');
      expect(_written(const JsonInteger(0)), '0');
      expect(
        _written(const JsonInteger(9223372036854775807)),
        '9223372036854775807',
      );
      expect(
        _written(const JsonInteger(-9223372036854775808)),
        '-9223372036854775808',
      );
      expect(_written(const JsonNumber(0.5)), '0.5');
      expect(_written(const JsonNumber(-1.5e-300)), '-1.5e-300');
      expect(_written(const JsonNumber(5e-324)), '5e-324');
      expect(_written(const JsonString('a"b\\c\n')), r'"a\"b\\c\n"');
      expect(_written(JsonArray(const [])), '[]');
      expect(_written(JsonObject(const [])), '{}');
    });

    test('an array, an object and a mix of both', () {
      expect(
        _written(
          JsonArray([
            const JsonInteger(1),
            const JsonString('a'),
            JsonNull.instance,
            const JsonBoolean(true),
            const JsonNumber(0.5),
          ]),
        ),
        '[1,"a",null,true,0.5]',
      );
      expect(
        _written(
          JsonObject([
            const MapEntry('10', JsonInteger(1)),
            const MapEntry('9', JsonInteger(2)),
            MapEntry('a', JsonArray(const [JsonBoolean(false)])),
          ]),
        ),
        '{"10":1,"9":2,"a":[false]}',
      );
    });

    test('keys by their UTF-8 bytes, not by their UTF-16 code units', () {
      final high = String.fromCharCode(0xe000);
      final supplementary = String.fromCharCodes([0xd800, 0xdc00]);
      // U+E000 sorts before U+10000 in UTF-8; in UTF-16 the surrogate 0xd800 sorts first.
      final object = JsonObject.fromMap({
        supplementary: const JsonInteger(2),
        high: const JsonInteger(1),
      });
      expect([for (final e in object.entries) e.key], [high, supplementary]);
      expect(_written(object), '{"$high":1,"$supplementary":2}');
      expect(_read('{"$high":1,"$supplementary":2}').value, object);
    });

    test(
      'into an open list, with the comma, and the tree counts its levels',
      () {
        final writer = JsonWriter()
          ..writeArrayStart()
          ..writeInt32(1);
        expect(
          writer.writeJsonValue(JsonArray(const [JsonInteger(2)])),
          WireReason.none,
        );
        writer.writeArrayEnd();
        expect(writer.toText(), '[1,[2]]');
      },
    );
  });

  group('refuses to write', () {
    test('a number that is an integer within int64 (integral-double)', () {
      for (final value in [
        1.0,
        -1.0,
        0.0,
        -0.0,
        9007199254740992.0,
        4503599627370496.0,
        -9223372036854775808.0,
        9223372036854774784.0,
      ]) {
        expect(
          _writeRefusal(JsonNumber(value)),
          WireReason.integralDouble,
          reason: '$value',
        );
      }
    });

    test('NaN and the infinities (non-finite)', () {
      for (final value in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(
          _writeRefusal(JsonNumber(value)),
          WireReason.nonFinite,
          reason: '$value',
        );
      }
    });

    test('a string or a key with an unpaired surrogate', () {
      expect(
        _writeRefusal(JsonString(String.fromCharCode(0xd800))),
        WireReason.unpairedSurrogate,
      );
      expect(
        _writeRefusal(
          JsonObject([
            MapEntry(String.fromCharCode(0xdc00), JsonNull.instance),
          ]),
        ),
        WireReason.unpairedSurrogate,
      );
    });

    test('a tree deeper than 64 levels, where the 65th container opens', () {
      expect(_written(_arrays(64)), '${'[' * 64}${']' * 64}');
      expect(_writeRefusal(_arrays(65)), WireReason.depth);
      expect(
        _writeRefusal(_arrays(65, const JsonInteger(0))),
        WireReason.depth,
      );
      expect(
        _written(_arrays(64, const JsonInteger(0))),
        '${'[' * 64}0${']' * 64}',
      );
      final objects = JsonObject([
        MapEntry('a', JsonObject([MapEntry('a', JsonObject(const []))])),
      ]);
      expect(_written(objects), '{"a":{"a":{}}}');
    });

    test('and writes nothing of a refused tree, even inside an open list', () {
      final writer = JsonWriter()
        ..writeArrayStart()
        ..writeInt32(1);
      final before = writer.toText();
      expect(
        writer.writeJsonValue(
          JsonArray([
            const JsonInteger(2),
            JsonObject([
              MapEntry('k', JsonArray(const [JsonNumber(1.0)])),
            ]),
          ]),
        ),
        WireReason.integralDouble,
      );
      expect(writer.toText(), before);
      writer
        ..writeInt32(3)
        ..writeArrayEnd();
      expect(writer.toText(), '[1,3]');
    });

    test('and the levels already open count', () {
      final writer = JsonWriter();
      for (var i = 0; i < 63; i++) {
        writer.writeArrayStart();
      }
      expect(writer.writeJsonValue(_arrays(1)), WireReason.none);
      expect(writer.writeJsonValue(_arrays(2)), WireReason.depth);
    });

    test('a whole number of 2^63 or more is range and writes nothing (OT-WIRE-542)', () {
      // Its canonical text has no fraction and, below 1e21, no exponent, so a reader would take it
      // for an integer outside int64. The writer refuses every such value, so every written tree
      // reads back identical.
      for (final value in const [
        9223372036854775808.0,
        -9223372036854777856.0,
        1e20,
        -1e20,
        1e21,
        1.7976931348623157e308,
        -1.7976931348623157e308,
      ]) {
        final writer = JsonWriter()..writeArrayStart();
        final before = writer.toText();
        expect(
          writer.writeJsonValue(JsonNumber(value)),
          WireReason.range,
          reason: '$value',
        );
        expect(
          writer.writeJsonValue(JsonArray([JsonNumber(value)])),
          WireReason.range,
          reason: 'in an array: $value',
        );
        expect(writer.toText(), before, reason: 'a refusal writes nothing');
      }
    });

    test(
      'the writer judges non-finite, then within int64, then outside it',
      () {
        final writer = JsonWriter();
        expect(
          writer.writeJsonValue(const JsonNumber(double.infinity)),
          WireReason.nonFinite,
        );
        expect(
          writer.writeJsonValue(const JsonNumber(-9223372036854775808.0)),
          WireReason.integralDouble,
        );
        expect(
          writer.writeJsonValue(const JsonNumber(9223372036854774784.0)),
          WireReason.integralDouble,
        );
        expect(
          writer.writeJsonValue(const JsonNumber(9223372036854775808.0)),
          WireReason.range,
        );
        expect(writer.toText(), isEmpty);
      },
    );
  });

  group('reads', () {
    test('what it writes, node for node', () {
      final trees = <JsonValue>[
        JsonNull.instance,
        const JsonBoolean(false),
        const JsonInteger(0),
        const JsonInteger(-9223372036854775808),
        const JsonInteger(9223372036854775807),
        const JsonNumber(0.5),
        const JsonNumber(-1.5e-300),
        const JsonNumber(5e-324),
        const JsonString(''),
        const JsonString('é\u{1F600}'),
        JsonArray([
          JsonArray(const []),
          JsonObject(const []),
          const JsonString('a'),
        ]),
        JsonObject([
          const MapEntry('', JsonInteger(1)),
          const MapEntry('B', JsonInteger(2)),
          const MapEntry('a', JsonNull.instance),
        ]),
      ];
      for (final tree in trees) {
        final text = _written(tree);
        expect(_read(text).value, tree, reason: text);
      }
    });

    test('an integer is not a number, whatever its value', () {
      expect(_read('1').value, const JsonInteger(1));
      expect(const JsonInteger(1), isNot(const JsonNumber(1)));
      expect(_read('0.5').value, const JsonNumber(0.5));
    });

    final refusals = <String, (String, WireReason)>{
      'a float with a trailing zero': ('1.50', WireReason.nonCanonicalText),
      'a whole float': ('1.0', WireReason.nonCanonicalText),
      'an exponent form of an integer': ('1e3', WireReason.nonCanonicalText),
      'an uppercase exponent': ('1E+21', WireReason.nonCanonicalText),
      'minus zero': ('-0', WireReason.nonCanonicalText),
      'minus zero as a float': ('-0.0', WireReason.nonCanonicalText),
      'a leading zero': ('01', WireReason.syntax),
      'a leading plus': ('+1', WireReason.syntax),
      'an integer above int64': ('9223372036854775808', WireReason.range),
      'an integer below int64': ('-9223372036854775809', WireReason.range),
      'a float that is an infinity': ('1e+309', WireReason.range),
      // The writer refuses these (OT-WIRE-542); a reader that took one would break OT-WIRE-001.
      'a whole float of 2^63 or more in exponent text': (
        '1e+21',
        WireReason.range,
      ),
      'a whole float below -2^63 in exponent text': (
        '-1.5e+300',
        WireReason.range,
      ),
      'the largest finite float': ('1.7976931348623157e+308', WireReason.range),
      'NaN': ('NaN', WireReason.syntax),
      'Infinity': ('Infinity', WireReason.syntax),
      'a quoted number read as a string': ('"1', WireReason.underRead),
      'keys out of order': (r'{"b":1,"a":2}', WireReason.unsortedKey),
      'a repeated key': (r'{"a":1,"a":2}', WireReason.duplicateKey),
      'a repeated key that is not adjacent': (
        r'{"a":1,"b":2,"a":3}',
        WireReason.unsortedKey,
      ),
      'a key that is no string': ('{1:2}', WireReason.syntax),
      'an escape that is not canonical': (
        r'"\u0041"',
        WireReason.nonCanonicalText,
      ),
      'whitespace': ('[1, 2]', WireReason.syntax),
      'a trailing comma': ('[1,]', WireReason.syntax),
      'a cut array': ('[1,2', WireReason.underRead),
      'a cut object': (r'{"a":1', WireReason.underRead),
      'a cut literal': ('tru', WireReason.underRead),
      'a bad literal': ('trux', WireReason.syntax),
      'a byte no token starts with': (']', WireReason.syntax),
      'a byte after the value': ('1 ', WireReason.syntax),
      'an empty text': ('', WireReason.underRead),
    };
    for (final entry in refusals.entries) {
      test('refuses ${entry.key}', () {
        final (text, reason) = entry.value;
        final result = _read(text);
        expect(result.value, isNull, reason: 'accepted $text');
        expect(result.reason, reason, reason: text);
      });
    }

    test(
      'judges the depth at the bracket: 64 levels pass, the 65th is refused',
      () {
        expect(_read('${'[' * 64}${']' * 64}').value, _arrays(64));
        expect(_read('${'[' * 65}${']' * 65}').reason, WireReason.depth);
        expect(_read('[' * 65).reason, WireReason.depth);
        final objects = '{"a":' * 64;
        expect(_read('$objects{${'}' * 64}}').reason, WireReason.depth);
        expect(_read('${'{"a":' * 63}{}${'}' * 63}').reason, WireReason.none);
      },
    );

    test('counts the levels of the slot it sits in', () {
      final reader = JsonReader(_bytes('${'[' * 63}${'[' * 2}${']' * 2}'));
      for (var i = 0; i < 63; i++) {
        expect(reader.readArrayStart(), isTrue);
      }
      expect(reader.readJsonValue(), isNull);
      expect(reader.reason, WireReason.depth);
    });

    test('a refusal finishes the reader', () {
      final reader = JsonReader(_bytes('[1,1.50]'));
      expect(reader.readJsonValue(), isNull);
      expect(reader.reason, WireReason.nonCanonicalText);
      expect(reader.readJsonValue(), isNull);
      expect(reader.reason, WireReason.nonCanonicalText);
    });
  });

  group('the tree', () {
    test('compares by value, and a number by its bits', () {
      expect(
        JsonArray(const [JsonInteger(1)]),
        JsonArray(const [JsonInteger(1)]),
      );
      expect(
        JsonObject(const [MapEntry('a', JsonNull.instance)]).hashCode,
        JsonObject(const [MapEntry('a', JsonNull.instance)]).hashCode,
      );
      expect(const JsonNumber(0.0), isNot(const JsonNumber(-0.0)));
      expect(const JsonNumber(double.nan), const JsonNumber(double.nan));
      expect(const JsonString('a'), isNot(const JsonInteger(1)));
    });

    test('cannot be changed through what it hands out', () {
      final source = <JsonValue>[const JsonInteger(1)];
      final array = JsonArray(source);
      source.add(const JsonInteger(2));
      expect(array.items, hasLength(1));
      expect(() => array.items.add(JsonNull.instance), throwsUnsupportedError);
      final entries = [
        const MapEntry<String, JsonValue>('a', JsonNull.instance),
      ];
      final object = JsonObject(entries);
      entries.clear();
      expect(object.entries, hasLength(1));
      expect(object.entries.clear, throwsUnsupportedError);
    });

    test(
      'an object refuses keys out of order or repeated when it is built',
      () {
        expect(
          () => JsonObject(const [
            MapEntry('b', JsonNull.instance),
            MapEntry('a', JsonNull.instance),
          ]),
          throwsArgumentError,
        );
        expect(
          () => JsonObject(const [
            MapEntry('a', JsonNull.instance),
            MapEntry('a', JsonNull.instance),
          ]),
          throwsArgumentError,
        );
      },
    );

    test('looks a key up by its UTF-8 order', () {
      final object = JsonObject.fromMap({
        'zeta': const JsonInteger(3),
        'alpha': const JsonInteger(1),
        'mid': const JsonInteger(2),
        '': const JsonInteger(0),
      });
      expect(object['alpha'], const JsonInteger(1));
      expect(object['zeta'], const JsonInteger(3));
      expect(object[''], const JsonInteger(0));
      expect(object['missing'], isNull);
      expect(
        [for (final e in object.entries) e.key],
        ['', 'alpha', 'mid', 'zeta'],
      );
    });
  });
}
