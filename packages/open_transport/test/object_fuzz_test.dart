// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-001 for objects, unions and `json` trees on JSON and on MessagePack: every accepted input
// writes back to exactly the same bytes, and a read never throws. Every single-byte replacement,
// deletion and truncation of a golden goes into the readers; whatever they accept must round trip byte
// for byte.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/catalog.dart';
import 'support/hand_written.dart';
import 'support/slot_codecs.dart';
import 'support/spec_source_loader.dart';

/// Bytes that change the structure of a JSON text, start or end a token, or are not UTF-8.
const List<int> _replacements = [
  0x00,
  0x20,
  0x22,
  0x2c,
  0x2d,
  0x2e,
  0x30,
  0x39,
  0x3a,
  0x5b,
  0x5c,
  0x5d,
  0x61,
  0x65,
  0x6e,
  0x74,
  0x7b,
  0x7d,
  0x80,
  0xff,
];

/// MessagePack bytes that change the structure: the headers of every container size, nil, the
/// booleans, the markers of every int, float and ext width, a byte no token starts with, and
/// bytes that are not UTF-8.
const List<int> _packReplacements = [
  0x00,
  0x01,
  0x7f,
  0x80,
  0x81,
  0x8f,
  0x90,
  0x91,
  0x92,
  0x95,
  0x9f,
  0xa0,
  0xa1,
  0xc0,
  0xc1,
  0xc2,
  0xc3,
  0xc4,
  0xca,
  0xcb,
  0xcc,
  0xcf,
  0xd0,
  0xd3,
  0xd5,
  0xd8,
  0xd9,
  0xdc,
  0xdd,
  0xde,
  0xe0,
  0xff,
];

/// Every single-byte replacement, deletion and prefix of [seed], replacing with [replacements].
Iterable<Uint8List> _mutations(
  Uint8List seed, [
  List<int> replacements = _replacements,
]) sync* {
  for (var i = 0; i < seed.length; i++) {
    for (final byte in replacements) {
      yield Uint8List.fromList(seed)..[i] = byte;
    }
    yield Uint8List.fromList([...seed.sublist(0, i), ...seed.sublist(i + 1)]);
    yield Uint8List.fromList(seed.sublist(0, i));
  }
}

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

String _hexOf(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Reads [bytes] with [read] and, when it accepts them, writes the value back with [write]. Returns
/// how many inputs were accepted (0 or 1) and fails on a throw, on a refusal without a reason, and on
/// a value that does not write back to the same bytes.
int _check(
  String label,
  Uint8List bytes,
  Object? Function(JsonReader) read,
  WireReason Function(JsonWriter, Object) write,
) {
  final reader = JsonReader(bytes);
  final Object? value;
  try {
    value = read(reader);
  } on Object catch (e) {
    fail('$label ${_hexOf(bytes)}: the read threw $e');
  }
  final reason = value == null ? reader.reason : reader.finish();
  if (value == null || reason != WireReason.none) {
    if (reader.reason == WireReason.none) {
      fail('$label ${_hexOf(bytes)}: refused without a reason');
    }
    return 0;
  }
  final writer = JsonWriter();
  final written = write(writer, value);
  if (written != WireReason.none) {
    fail(
      '$label ${_hexOf(bytes)}: accepted, but the writer refuses ${written.code}',
    );
  }
  if (_hexOf(writer.toBytes()) != _hexOf(bytes)) {
    fail(
      '$label: accepted ${utf8.decode(bytes, allowMalformed: true)} but wrote '
      '${utf8.decode(writer.toBytes())}',
    );
  }
  return 1;
}

/// The MessagePack form of [_check]: reads [bytes] with [read] and, when it accepts them, writes the
/// value back with [write].
int _checkPack(
  String label,
  Uint8List bytes,
  Object? Function(MessagePackReader) read,
  WireReason Function(MessagePackWriter, Object) write,
) {
  final reader = MessagePackReader(bytes);
  final Object? value;
  try {
    value = read(reader);
  } on Object catch (e) {
    fail('$label ${_hexOf(bytes)}: the read threw $e');
  }
  final reason = value == null ? reader.reason : reader.finish();
  if (value == null || reason != WireReason.none) {
    if (reader.reason == WireReason.none) {
      fail('$label ${_hexOf(bytes)}: refused without a reason');
    }
    return 0;
  }
  final writer = MessagePackWriter();
  final written = write(writer, value);
  if (written != WireReason.none) {
    fail(
      '$label ${_hexOf(bytes)}: accepted, but the writer refuses ${written.code}',
    );
  }
  if (_hexOf(writer.toBytes()) != _hexOf(bytes)) {
    fail(
      '$label: accepted ${_hexOf(bytes)} but wrote ${_hexOf(writer.toBytes())}',
    );
  }
  return 1;
}

Uint8List _fromHex(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

void main() {
  late Catalog catalog;

  setUpAll(() async {
    catalog = Catalog.parse(
      await (await openSpecSource()).read('objects.catalog.json'),
    );
  });

  void fuzzCatalog(String label, String kind, String slot, String seed) {
    test(
      '$label: every mutation is refused or round trips, through the catalog interpreter',
      () {
        final codec = slotCodec(kind, slot, catalog)!;
        var accepted = 0;
        var total = 0;
        for (final mutation in [_bytes(seed), ..._mutations(_bytes(seed))]) {
          total++;
          accepted += _check(label, mutation, codec.readJson, codec.writeJson);
        }
        expect(
          accepted,
          greaterThan(0),
          reason: 'the golden itself is accepted',
        );
        expect(accepted, lessThan(total));
      },
    );
  }

  fuzzCatalog(
    'Flat5',
    'ref',
    'Flat5',
    '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
  );
  fuzzCatalog(
    'Leaf',
    'ref',
    'Leaf',
    '{"id":"123e4567-e89b-42d3-a456-426614174000","kind":"doc","createdAt":"2026-11-15T14:30:00.000000Z","zoom":3,"note":null,"title":"t"}',
  );
  fuzzCatalog(
    'Holder',
    'ref',
    'Holder',
    '{"flat":{"alpha":1,"beta":null,"delta":0,"epsilon":null,"gamma":"g"},"leaf":null,"rows":[{"alpha":2,"beta":"y","delta":-1,"epsilon":6,"gamma":"a"}]}',
  );
  fuzzCatalog(
    'Page<Flat5>',
    'generic',
    'Page<Flat5>',
    '{"items":[{"alpha":1,"beta":null,"delta":0,"epsilon":null,"gamma":"g"}],"next":null,"total":1}',
  );
  fuzzCatalog(
    'Shape',
    'union',
    'list<Shape>',
    '[{"\$type":"circle","label":null,"radius":1},{"\$type":"square","side":2}]',
  );
  fuzzCatalog(
    'json tree',
    'json',
    'json',
    '{"10":1,"9":[null,true,-5,0.5,"a\\n"],"a":{"x":{}}}',
  );

  void fuzzCatalogPack(String label, String kind, String slot, String seed) {
    test(
      '$label (MessagePack): every mutation is refused or round trips, through the catalog interpreter',
      () {
        final codec = slotCodec(kind, slot, catalog)!;
        var accepted = 0;
        var total = 0;
        final bytes = _fromHex(seed);
        for (final mutation in [
          bytes,
          ..._mutations(bytes, _packReplacements),
        ]) {
          total++;
          accepted += _checkPack(
            label,
            mutation,
            codec.readMsgPack,
            codec.writeMsgPack,
          );
        }
        expect(
          accepted,
          greaterThan(0),
          reason: 'the golden itself is accepted',
        );
        expect(accepted, lessThan(total));
      },
    );
  }

  fuzzCatalogPack('Flat5', 'ref', 'Flat5', '9507a178d5183c0005a167');
  fuzzCatalogPack(
    'Leaf',
    'ref',
    'Leaf',
    '96d811123e4567e89b42d3a456426614174000a3646f63bb323032362d31312d31355431343a33303a30302e3030303030305ac0c0a174',
  );
  fuzzCatalogPack(
    'Holder',
    'ref',
    'Holder',
    '939501a178d5183c0005a16796d811123e4567e89b42d3a456426614174000a3646f63bb323032362d31312d31355431343a33303a30302e3030303030305ac0c0a174929502c0d5180000c0a1619503a179d518bc0006a162',
  );
  fuzzCatalogPack(
    'Page<Flat5>',
    'generic',
    'Page<Flat5>',
    '93919501c0d5180000c0a167c001',
  );
  fuzzCatalogPack('Shape', 'union', 'list<Shape>', '929300c001920102');
  fuzzCatalogPack('json tree', 'json', 'json', '83a2313001a13902a16191c2');
  fuzzCatalogPack(
    'json tree with floats and strings',
    'json',
    'json',
    '9501a161c0c3cb3fe0000000000000',
  );

  test('the hand-written MessagePack Flat5, Wide20 and Shape: every mutation is refused or round trips', () {
    final wide = Wide20(
      [for (var i = 0; i < 10; i++) i + 1],
      [for (var i = 0; i < 10; i++) String.fromCharCode(0x61 + i)],
    );
    final wideWriter = MessagePackWriter();
    expect(writeWide20MsgPack(wideWriter, wide), WireReason.none);
    final seeds =
        <
          (
            String,
            Uint8List,
            Object? Function(MessagePackReader),
            WireReason Function(MessagePackWriter, Object),
          )
        >[
          (
            'Flat5',
            _fromHex('9507a178d5183c0005a167'),
            readFlat5MsgPack,
            (w, v) => writeFlat5MsgPack(w, v as Flat5),
          ),
          (
            'Shape',
            _fromHex('9300a16305'),
            readShapeMsgPack,
            (w, v) => writeShapeMsgPack(w, v as Shape),
          ),
          (
            'Wide20',
            wideWriter.toBytes(),
            readWide20MsgPack,
            (w, v) => writeWide20MsgPack(w, v as Wide20),
          ),
        ];
    for (final (label, seed, read, write) in seeds) {
      var accepted = 0;
      for (final mutation in [seed, ..._mutations(seed, _packReplacements)]) {
        accepted += _checkPack(label, mutation, read, write);
      }
      expect(accepted, greaterThan(0), reason: label);
    }
  });

  test('the hand-written Flat5, Wide20 and Shape: every mutation is refused or round trips', () {
    final wide = _bytes(
      '{"m00":1,"m01":"a","m02":2,"m03":"b","m04":3,"m05":"c","m06":4,"m07":"d","m08":5,"m09":"e",'
      '"m10":6,"m11":"f","m12":7,"m13":"g","m14":8,"m15":"h","m16":9,"m17":"i","m18":10,"m19":"j"}',
    );
    final seeds =
        <
          (
            String,
            String,
            Object? Function(JsonReader),
            WireReason Function(JsonWriter, Object),
          )
        >[
          (
            'Flat5',
            '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
            readFlat5,
            (w, v) => writeFlat5(w, v as Flat5),
          ),
          (
            'Shape',
            '{"\$type":"circle","label":"c","radius":5}',
            readShape,
            (w, v) => writeShape(w, v as Shape),
          ),
          (
            'Wide20',
            utf8.decode(wide),
            readWide20,
            (w, v) => writeWide20(w, v as Wide20),
          ),
        ];
    for (final (label, seed, read, write) in seeds) {
      var accepted = 0;
      for (final mutation in [_bytes(seed), ..._mutations(_bytes(seed))]) {
        accepted += _check(label, mutation, read, write);
      }
      expect(accepted, greaterThan(0), reason: label);
    }
  });

  test('a body that is not UTF-8 or holds a NUL never reaches a member', () {
    for (final bytes in [
      Uint8List.fromList([0x7b, 0x22, 0xff, 0x22, 0x3a, 0x31, 0x7d]),
      Uint8List.fromList([0x7b, 0x22, 0x61, 0x00, 0x22, 0x3a, 0x31, 0x7d]),
    ]) {
      final reader = JsonReader(bytes);
      expect(readFlat5(reader), isNull);
      expect(reader.reason, isNot(WireReason.none));
    }
  });
}
