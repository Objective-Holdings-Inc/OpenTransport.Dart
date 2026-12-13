// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The `json` kind on MessagePack (OT-WIRE-540, 541, 542, 600, 603, 604, design lock D19): a value tree
// of nil, booleans, the int family, float 64, str, array and map, keys in ascending order of their UTF-8
// bytes, the depth limit of 64. Every refusal asserts its exact reason; the vectors of `objects.json` prove
// the same rules through the catalog interpreter.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

Uint8List _hex(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

String _hexOf(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

({JsonValue? value, WireReason reason}) _read(String hex) {
  final reader = MessagePackReader(_hex(hex));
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
  final writer = MessagePackWriter();
  expect(writer.writeJsonValue(value), WireReason.none);
  return _hexOf(writer.toBytes());
}

WireReason _writeRefusal(JsonValue value) {
  final writer = MessagePackWriter();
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
    test('every node as its one form', () {
      expect(_written(JsonNull.instance), 'c0');
      expect(_written(const JsonBoolean(true)), 'c3');
      expect(_written(const JsonBoolean(false)), 'c2');
      expect(_written(const JsonInteger(0)), '00');
      expect(_written(const JsonInteger(-5)), 'fb');
      expect(_written(const JsonInteger(200)), 'ccc8');
      expect(_written(const JsonInteger(-129)), 'd1ff7f');
      expect(
        _written(const JsonInteger(9223372036854775807)),
        'cf7fffffffffffffff',
      );
      expect(
        _written(const JsonInteger(-9223372036854775808)),
        'd38000000000000000',
      );
      expect(_written(const JsonNumber(0.5)), 'cb3fe0000000000000');
      expect(_written(const JsonNumber(-0.5)), 'cbbfe0000000000000');
      expect(_written(const JsonString('')), 'a0');
      expect(_written(const JsonString('a"b\\c\n')), 'a66122625c630a');
    });

    test('an array, an object and a mix of both', () {
      expect(
        _written(
          JsonArray(const [
            JsonInteger(1),
            JsonString('a'),
            JsonNull.instance,
            JsonBoolean(true),
            JsonNumber(0.5),
          ]),
        ),
        '9501a161c0c3cb3fe0000000000000',
      );
      expect(_written(JsonObject(const [])), '80');
      expect(
        _written(
          JsonObject([
            const MapEntry('10', JsonInteger(1)),
            const MapEntry('9', JsonInteger(2)),
            MapEntry('a', JsonArray(const [JsonBoolean(false)])),
          ]),
        ),
        '83a2313001a13902a16191c2',
      );
    });

    test('keys by their UTF-8 bytes, not by their UTF-16 code units', () {
      final tree = JsonObject.fromMap({
        '\u{1F600}': const JsonInteger(1),
        '￿': const JsonInteger(2),
      });
      expect(tree.entries.first.key, '￿');
      expect(_written(tree), '82a3efbfbf02a4f09f988001');
    });

    test(
      'an array of 16 items and a string of 32 bytes take the next header',
      () {
        final items = JsonArray([for (var i = 0; i < 16; i++) JsonInteger(i)]);
        expect(_written(items), startsWith('dc0010'));
        expect(_written(JsonString('a' * 32)), startsWith('d920'));
        final entries = JsonObject([
          for (var i = 0; i < 16; i++)
            MapEntry('k${i.toString().padLeft(2, '0')}', JsonInteger(i)),
        ]);
        expect(_written(entries), startsWith('de0010'));
      },
    );
  });

  group('refuses to write', () {
    test('a number that is an integer within int64 (integral-double)', () {
      for (final value in const [
        1.0,
        -1.0,
        0.0,
        -0.0,
        9007199254740992.0,
        9223372036854774784.0,
        -9223372036854775808.0,
      ]) {
        expect(
          _writeRefusal(JsonNumber(value)),
          WireReason.integralDouble,
          reason: '$value',
        );
        expect(
          _writeRefusal(JsonArray([JsonNumber(value)])),
          WireReason.integralDouble,
          reason: 'in an array: $value',
        );
      }
    });

    test('NaN and the infinities (non-finite)', () {
      for (final value in const [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(_writeRefusal(JsonNumber(value)), WireReason.nonFinite);
      }
    });

    test(
      'a whole number of 2^63 or more is range, as on JSON (OT-WIRE-542)',
      () {
        for (final value in const [
          9223372036854775808.0,
          -9223372036854777856.0,
          1e20,
          -1e20,
          1e21,
          1.7976931348623157e308,
          -1.7976931348623157e308,
        ]) {
          expect(
            _writeRefusal(JsonNumber(value)),
            WireReason.range,
            reason: '$value',
          );
          expect(
            _writeRefusal(JsonArray([JsonNumber(value)])),
            WireReason.range,
            reason: 'in an array: $value',
          );
        }
      },
    );

    test('a string or a key with an unpaired surrogate', () {
      expect(
        _writeRefusal(const JsonString('a\ud800')),
        WireReason.unpairedSurrogate,
      );
      expect(
        _writeRefusal(
          JsonObject(const [MapEntry('\udc00', JsonNull.instance)]),
        ),
        WireReason.unpairedSurrogate,
      );
    });

    test('a tree deeper than 64 levels, where the 65th container opens', () {
      expect(_written(_arrays(64)), '${'91' * 63}90');
      expect(_writeRefusal(_arrays(65)), WireReason.depth);
      expect(
        _writeRefusal(_arrays(65, const JsonInteger(0))),
        WireReason.depth,
      );
      expect(_written(_arrays(64, const JsonInteger(0))), '${'91' * 64}00');
      var objects = JsonObject(const []) as JsonValue;
      for (var i = 1; i < 65; i++) {
        objects = JsonObject([MapEntry('a', objects)]);
      }
      expect(_writeRefusal(objects), WireReason.depth);
    });

    test('and writes nothing of a refused tree, even inside an open list', () {
      final writer = MessagePackWriter()
        ..writeArrayHeader(3)
        ..writeInt32(1);
      final before = _hexOf(writer.toBytes());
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
      expect(_hexOf(writer.toBytes()), before);
      writer
        ..writeInt32(3)
        ..writeInt32(4)
        ..endContainer();
      expect(_hexOf(writer.toBytes()), '93010304');
    });

    test(
      'and the open levels are as they were, so the next tree is judged afresh',
      () {
        final writer = MessagePackWriter();
        expect(writer.writeJsonValue(_arrays(65)), WireReason.depth);
        expect(writer.writeJsonValue(_arrays(64)), WireReason.none);
      },
    );

    test('and the levels already open count', () {
      final writer = MessagePackWriter();
      for (var i = 0; i < 63; i++) {
        writer.writeArrayHeader(1);
      }
      expect(writer.writeJsonValue(_arrays(1)), WireReason.none);
      expect(writer.writeJsonValue(_arrays(2)), WireReason.depth);
    });

    test(
      'the writer judges non-finite, then within int64, then outside it',
      () {
        final writer = MessagePackWriter();
        expect(
          writer.writeJsonValue(const JsonNumber(double.infinity)),
          WireReason.nonFinite,
        );
        expect(
          writer.writeJsonValue(const JsonNumber(-9223372036854775808.0)),
          WireReason.integralDouble,
        );
        expect(
          writer.writeJsonValue(const JsonNumber(9223372036854775808.0)),
          WireReason.range,
        );
        expect(writer.length, 0);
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
        JsonArray([for (var i = 0; i < 300; i++) JsonInteger(i)]),
      ];
      for (final tree in trees) {
        final hex = _written(tree);
        expect(_read(hex).value, tree, reason: hex);
      }
    });

    test('an integer is not a number, whatever its value', () {
      expect(_read('01').value, const JsonInteger(1));
      expect(_read('cb3fe0000000000000').value, const JsonNumber(0.5));
      expect(const JsonInteger(1), isNot(const JsonNumber(1)));
    });

    test('refuses a whole float of 2^63 or more, as the writer does (OT-WIRE-001, OT-WIRE-542)', () {
      // Both writers refuse these (`range`), so a reader that took one would break
      // `write(read(bytes)) == bytes`. 2^63, -2^63 - 2048, 1e21 and the largest finite value.
      for (final hex in [
        'cb43e0000000000000',
        'cbc3e0000000000001',
        'cb444b1ae4d6e2ef50',
        'cb7fefffffffffffff',
        'cbffefffffffffffff',
      ]) {
        final result = _read(hex);
        expect(result.value, isNull, reason: 'accepted $hex');
        expect(result.reason, WireReason.range, reason: hex);
      }
    });

    final refusals = <String, (String, WireReason)>{
      'a float that holds 1': ('cb3ff0000000000000', WireReason.integralDouble),
      'minus zero as a float': (
        'cb8000000000000000',
        WireReason.integralDouble,
      ),
      'the largest whole float within int64': (
        'cb43dfffffffffffff',
        WireReason.integralDouble,
      ),
      'minus 2^63 as a float': (
        'cbc3e0000000000000',
        WireReason.integralDouble,
      ),
      'NaN': ('cb7ff8000000000000', WireReason.nonFinite),
      'an infinity': ('cb7ff0000000000000', WireReason.nonFinite),
      'a float 32': ('ca3f000000', WireReason.wrongType),
      'bin': ('c40100', WireReason.wrongType),
      'bin 16': ('c5000100', WireReason.wrongType),
      'a fixext': ('d40100', WireReason.wrongType),
      'the timestamp ext': ('d6ff00000000', WireReason.wrongType),
      'an ext 8': ('c70100aa', WireReason.wrongType),
      'an integer above int64': ('cf8000000000000000', WireReason.range),
      'the largest uint 64': ('cfffffffffffffffff', WireReason.range),
      'an integer that is not shortest': ('cc00', WireReason.nonShortest),
      'an int 64 that fits int32': (
        'd3ffffffffffffff00',
        WireReason.nonShortest,
      ),
      'a byte no token starts with': ('c1', WireReason.syntax),
      'a byte no token starts with inside an array': (
        '91c1',
        WireReason.syntax,
      ),
      'an empty body': ('', WireReason.underRead),
      'an array that is cut': ('9201', WireReason.underRead),
      'an array count beyond the body': ('ddffffffff01', WireReason.underRead),
      'a map count beyond the body': ('df00ffffff01', WireReason.underRead),
      'an array header that is not shortest': (
        'dc000101',
        WireReason.nonShortest,
      ),
      'a map header that is not shortest': (
        'de0001a16101',
        WireReason.nonShortest,
      ),
      'a string header that is not shortest': (
        'd90161',
        WireReason.nonShortest,
      ),
      'a string that is not UTF-8': ('a1ff', WireReason.invalidUtf8),
      'keys out of order': ('82a16201a16102', WireReason.unsortedKey),
      'a repeated key': ('82a16101a16102', WireReason.duplicateKey),
      'a repeated key that is not adjacent': (
        '83a16101a16202a16103',
        WireReason.unsortedKey,
      ),
      'a key that is no string': ('810101', WireReason.wrongType),
      'a nil key': ('81c001', WireReason.nullNotAllowed),
      'bytes after the value': ('0000', WireReason.trailingBytes),
    };
    for (final entry in refusals.entries) {
      test('refuses ${entry.key}', () {
        final (hex, reason) = entry.value;
        final result = _read(hex);
        expect(result.value, isNull, reason: 'accepted $hex');
        expect(result.reason, reason, reason: hex);
      });
    }

    test(
      'judges the depth at the header: 64 levels pass, the 65th is refused',
      () {
        expect(_read('${'91' * 63}90').value, _arrays(64));
        expect(_read('${'91' * 64}90').reason, WireReason.depth);
        expect(_read('91' * 65).reason, WireReason.underRead);
        expect(
          _read('${'91' * 64}00').value,
          _arrays(64, const JsonInteger(0)),
        );
        expect(_read('${'91' * 65}00').reason, WireReason.depth);
        expect(_read('${'81a161' * 64}80').reason, WireReason.depth);
        expect(_read('${'81a161' * 63}80').reason, WireReason.none);
      },
    );

    test('counts the levels of the slot it sits in', () {
      final reader = MessagePackReader(_hex('${'91' * 63}9190'));
      for (var i = 0; i < 63; i++) {
        expect(reader.readArrayHeader(), 1);
      }
      expect(reader.readJsonValue(), isNull);
      expect(reader.reason, WireReason.depth);
    });

    test('a refusal finishes the reader', () {
      final reader = MessagePackReader(_hex('92cb3ff000000000000001'));
      expect(reader.readJsonValue(), isNull);
      expect(reader.reason, WireReason.integralDouble);
      expect(reader.readJsonValue(), isNull);
      expect(reader.reason, WireReason.integralDouble);
    });

    test('one tree is the same tree on both wires', () {
      final tree = JsonObject([
        MapEntry(
          '9',
          JsonArray(const [
            JsonNull.instance,
            JsonNumber(0.5),
            JsonString('é'),
          ]),
        ),
        const MapEntry('a', JsonInteger(-5)),
      ]);
      final json = JsonWriter();
      expect(json.writeJsonValue(tree), WireReason.none);
      final fromJson = JsonReader(json.toBytes()).readJsonValue();
      final fromPack = MessagePackReader(_hex(_written(tree))).readJsonValue();
      expect(fromJson, tree);
      expect(fromPack, tree);
    });
  });
}
