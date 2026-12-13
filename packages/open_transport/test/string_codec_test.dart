// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-014, 022, 024: strings are strict UTF-8 on MessagePack and strict canonical JSON, with no
// replacement character anywhere. `dart:convert` is used here only as an independent oracle.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/kind_codecs.dart';

Uint8List _msgPack(String value) {
  final writer = MessagePackWriter();
  expect(writer.writeString(value), WireReason.none);
  return writer.toBytes();
}

Uint8List _json(String value) {
  final writer = JsonWriter();
  expect(writer.writeString(value), WireReason.none);
  return writer.toBytes();
}

String? _readMsgPack(Uint8List bytes) {
  final reader = MessagePackReader(bytes);
  final value = reader.readString();
  return value != null && reader.finish() == WireReason.none ? value : null;
}

String? _readJson(Uint8List bytes) {
  final reader = JsonReader(bytes);
  final value = reader.readString();
  return value != null && reader.finish() == WireReason.none ? value : null;
}

WireReason _msgPackReason(List<int> bytes) {
  final reader = MessagePackReader(Uint8List.fromList(bytes));
  final value = reader.readString();
  return value == null ? reader.reason : reader.finish();
}

WireReason _jsonReason(List<int> bytes) {
  final reader = JsonReader(Uint8List.fromList(bytes));
  final value = reader.readString();
  return value == null ? reader.reason : reader.finish();
}

void main() {
  test('every Unicode scalar value round trips on both wires', () {
    const chunk = 2048;
    for (var first = 0; first <= 0x10ffff; first += chunk) {
      final scalars = <int>[
        for (var s = first; s < first + chunk && s <= 0x10ffff; s++)
          if (s < 0xd800 || s > 0xdfff) s,
      ];
      final value = String.fromCharCodes(scalars);
      expect(utf8.decode(_msgPack(value).sublist(_headerLength(value))), value);
      expect(_readMsgPack(_msgPack(value)), value, reason: 'msgpack $first');
      expect(_readJson(_json(value)), value, reason: 'json $first');
    }
  });

  test(
    'a string is the same bytes as the oracle encodes, in the shortest header',
    () {
      final random = Random(5);
      for (var i = 0; i < 2000; i++) {
        final length = random.nextInt(i.isEven ? 40 : 300);
        final value = String.fromCharCodes([
          for (var j = 0; j < length; j++) _randomScalar(random),
        ]);
        final payload = utf8.encode(value);
        final written = _msgPack(value);
        final header = written.length - payload.length;
        expect(written.sublist(header), payload);
        final expectedHeader = payload.length < 32
            ? 1
            : (payload.length < 256 ? 2 : 3);
        expect(header, expectedHeader, reason: 'length ${payload.length}');
      }
    },
  );

  test(
    'random byte strings are accepted exactly when the oracle accepts them',
    () {
      final random = Random(6);
      // Bytes biased toward every UTF-8 lead and continuation range.
      const pools = [
        [0x00, 0x41, 0x7f],
        [0x80, 0xa0, 0xbf, 0x8f, 0x90, 0x9f],
        [0xc0, 0xc1, 0xc2, 0xdf, 0xe0, 0xe1, 0xec, 0xed, 0xee, 0xef],
        [0xf0, 0xf1, 0xf3, 0xf4, 0xf5, 0xf8, 0xff],
      ];
      var accepted = 0;
      for (var i = 0; i < 300000; i++) {
        final length = random.nextInt(7);
        final payload = Uint8List.fromList([
          for (var j = 0; j < length; j++) _pick(random, pools),
        ]);
        String? expected;
        try {
          expected = utf8.decode(payload);
        } on FormatException {
          expected = null;
        }
        final body = Uint8List.fromList([0xa0 + length, ...payload]);
        final got = _readMsgPack(body);
        expect(got, expected, reason: bytesToHex(payload));
        final jsonBody = Uint8List.fromList([0x22, ...payload, 0x22]);
        final controls = payload.any((b) => b < 0x20 || b == 0x22 || b == 0x5c);
        if (!controls) {
          expect(_readJson(jsonBody), expected, reason: bytesToHex(payload));
        }
        if (expected != null) {
          accepted++;
        }
      }
      expect(accepted, greaterThan(1000));
    },
  );

  test(
    'the ill-formed UTF-8 forms are refused as invalid-utf8 on both wires',
    () {
      const bad = [
        [0xc0, 0x80], // overlong NUL
        [0xc1, 0xbf], // overlong
        [0xe0, 0x80, 0x80], // overlong
        [0xe0, 0x9f, 0xbf], // overlong
        [0xf0, 0x80, 0x80, 0x80], // overlong
        [0xf0, 0x8f, 0xbf, 0xbf], // overlong
        [0xed, 0xa0, 0x80], // U+D800
        [0xed, 0xbf, 0xbf], // U+DFFF
        [0xf4, 0x90, 0x80, 0x80], // U+110000
        [0xf5, 0x80, 0x80, 0x80], // above U+10FFFF
        [0xf8, 0x88, 0x80, 0x80, 0x80],
        [0x80], // a lone continuation byte
        [0xbf],
        [0xc2], // truncated
        [0xe2, 0x82], // truncated
        [0xf0, 0x9f, 0x98], // truncated
        [0xc2, 0x41], // a lead followed by a non-continuation
        [0xff],
      ];
      for (final payload in bad) {
        final body = [0xa0 + payload.length, ...payload];
        expect(
          _msgPackReason(body),
          WireReason.invalidUtf8,
          reason: '$payload',
        );
        expect(
          _jsonReason([0x22, ...payload, 0x22]),
          WireReason.invalidUtf8,
          reason: '$payload',
        );
      }
    },
  );

  test('a writer refuses every unpaired surrogate and writes nothing', () {
    for (final value in [
      '\ud800',
      '\udbff',
      '\udc00',
      '\udfff',
      'a\ud800',
      '\ud800a',
      '\udc00\ud800',
      'ab\udc00cd',
      '😀\ud83d',
      '\ude00😀',
    ]) {
      final msgPack = MessagePackWriter();
      expect(msgPack.writeString(value), WireReason.unpairedSurrogate);
      expect(msgPack.length, 0);
      final json = JsonWriter();
      expect(json.writeString(value), WireReason.unpairedSurrogate);
      expect(json.length, 0);
    }
    final map = MessagePackWriter();
    expect(map.writeMapHeader(1), WireReason.none);
    expect(map.writeMapKey('\ud800'), WireReason.unpairedSurrogate);
  });

  test('JSON writes exactly the escapes of OT-WIRE-022', () {
    const named = {8: r'\b', 9: r'\t', 10: r'\n', 12: r'\f', 13: r'\r'};
    for (var unit = 0; unit < 0x20; unit++) {
      final text = utf8.decode(_json(String.fromCharCode(unit)));
      final expected =
          named[unit] ?? '\\u00${unit.toRadixString(16).padLeft(2, '0')}';
      expect(text, '"$expected"');
    }
    expect(utf8.decode(_json('"\\')), r'"\"\\"');
    // Everything else is raw: DEL, the solidus, U+2028 and the supplementary planes.
    expect(utf8.decode(_json('\u007f/ 😀')), '"\u007f/ 😀"');
  });

  test('JSON refuses every other escape, with the reason of OT-WIRE-022', () {
    final cases = <String, WireReason>{
      r'"\/"': WireReason.nonCanonicalText,
      r'"\u0041"': WireReason.nonCanonicalText,
      r'"\u001F"': WireReason.nonCanonicalText,
      r'"\u001f"': WireReason.none,
      r'"\u0008"': WireReason.nonCanonicalText,
      r'"\u0009"': WireReason.nonCanonicalText,
      r'"\u000a"': WireReason.nonCanonicalText,
      r'"\u000c"': WireReason.nonCanonicalText,
      r'"\u000d"': WireReason.nonCanonicalText,
      r'"\u0020"': WireReason.nonCanonicalText,
      r'"\u007f"': WireReason.nonCanonicalText,
      r'"\ud800"': WireReason.nonCanonicalText,
      r'"\ud83d\ude00"': WireReason.nonCanonicalText,
      r'"\u00e9"': WireReason.nonCanonicalText,
      r'"\u0100"': WireReason.nonCanonicalText,
      r'"\x41"': WireReason.syntax,
      r'"\a"': WireReason.syntax,
      r'"\u12g4"': WireReason.syntax,
      r'"\u12"': WireReason.syntax,
      r'"\u1': WireReason.underRead,
      r'"\u': WireReason.underRead,
      r'"\': WireReason.underRead,
      r'"abc': WireReason.underRead,
      '"a\u0000b"': WireReason.syntax,
      '"a\nb"': WireReason.syntax,
      '"a\tb"': WireReason.syntax,
      '"a"x': WireReason.syntax,
      ' "a"': WireReason.syntax,
      '"a" ': WireReason.syntax,
      "'a'": WireReason.syntax,
      '': WireReason.underRead,
      '"': WireReason.underRead,
    };
    for (final entry in cases.entries) {
      expect(
        _jsonReason(utf8.encode(entry.key)),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('every proper prefix of a canonical JSON string is under-read', () {
    for (final value in ['abc', 'é', '😀x', 'a\nb', '\u0001', 'q"\\']) {
      final text = _json(value);
      for (var cut = 0; cut < text.length; cut++) {
        expect(
          _jsonReason(text.sublist(0, cut)),
          WireReason.underRead,
          reason: '$value cut at $cut',
        );
      }
    }
  });

  test('every proper prefix of a MessagePack string is under-read', () {
    for (final value in ['abc', 'é', '😀x', 'a' * 40, 'é' * 200]) {
      final body = _msgPack(value);
      for (var cut = 0; cut < body.length; cut++) {
        expect(
          _msgPackReason(body.sublist(0, cut)),
          WireReason.underRead,
          reason: '$value cut at $cut',
        );
      }
    }
  });

  test('random strings round trip on both wires, and the JSON text is what the oracle writes', () {
    final random = Random(7);
    for (var i = 0; i < 5000; i++) {
      final length = random.nextInt(60);
      final value = String.fromCharCodes([
        for (var j = 0; j < length; j++) _randomScalar(random),
      ]);
      expect(_readMsgPack(_msgPack(value)), value);
      final json = _json(value);
      expect(_readJson(json), value);
      expect(utf8.decode(json), _oracleJson(value));
    }
  });

  test('map keys compare by UTF-8 bytes, not by UTF-16 code units', () {
    final random = Random(8);
    int bytewise(String a, String b) {
      final left = utf8.encode(a);
      final right = utf8.encode(b);
      for (var i = 0; i < left.length && i < right.length; i++) {
        if (left[i] != right[i]) {
          return left[i].compareTo(right[i]);
        }
      }
      return left.length.compareTo(right.length);
    }

    final pool = [
      'a',
      'B',
      'é',
      '퟿',
      '',
      'Ａ',
      '￿',
      '\u{10000}',
      '\u{10400}',
      '\u{10ffff}',
    ];
    for (var i = 0; i < 20000; i++) {
      final a = [
        for (var j = random.nextInt(3); j >= 0; j--)
          pool[random.nextInt(pool.length)],
      ].join();
      final b = [
        for (var j = random.nextInt(3); j >= 0; j--)
          pool[random.nextInt(pool.length)],
      ].join();
      expect(
        MapKeyOrder.compare(a, b).sign,
        bytewise(a, b).sign,
        reason: '${a.runes.toList()} ${b.runes.toList()}',
      );
    }
    // The case the vectors pin: U+FF21 sorts before U+10400 though its UTF-16 unit is larger.
    expect(MapKeyOrder.compare('Ａ', '\u{10400}'), lessThan(0));
    expect('Ａ'.compareTo('\u{10400}'), greaterThan(0));
  });
}

int _pick(Random random, List<List<int>> pools) {
  final pool = pools[random.nextInt(pools.length)];
  return pool[random.nextInt(pool.length)];
}

int _headerLength(String value) {
  final length = utf8.encode(value).length;
  return length < 32 ? 1 : (length < 256 ? 2 : (length < 65536 ? 3 : 5));
}

int _randomScalar(Random random) {
  switch (random.nextInt(6)) {
    case 0:
      return random.nextInt(0x80);
    case 1:
      return 0x80 + random.nextInt(0x780);
    case 2:
      return 0x800 + random.nextInt(0xd800 - 0x800);
    case 3:
      return 0xe000 + random.nextInt(0x2000);
    case 4:
      return 0x10000 + random.nextInt(0x100000);
    default:
      return random.nextInt(0x20);
  }
}

/// The JSON text of the canonical rules written with the oracle's `jsonEncode`, which escapes the
/// same characters but writes `\u007f`-free output: a check only, never on the wire path.
String _oracleJson(String value) {
  final buffer = StringBuffer('"');
  for (final unit in value.codeUnits) {
    switch (unit) {
      case 0x22:
        buffer.write(r'\"');
      case 0x5c:
        buffer.write(r'\\');
      case 8:
        buffer.write(r'\b');
      case 9:
        buffer.write(r'\t');
      case 10:
        buffer.write(r'\n');
      case 12:
        buffer.write(r'\f');
      case 13:
        buffer.write(r'\r');
      default:
        buffer.write(
          unit < 0x20
              ? '\\u00${unit.toRadixString(16).padLeft(2, '0')}'
              : String.fromCharCode(unit),
        );
    }
  }
  return (buffer..write('"')).toString();
}
