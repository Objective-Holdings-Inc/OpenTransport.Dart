// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-001: every accepted input writes back to exactly the same bytes, so a reader accepts one
// form per value and nothing else. Random inputs and single-byte mutations of every golden of
// wire.json go into the readers of the new kinds: a read never throws, and whatever it accepts must
// round trip byte for byte.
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
import 'support/slot_codecs.dart';
import 'support/spec_source_loader.dart';
import 'support/vector_file.dart';

/// The slots the fuzz covers (`list<json>` is the depth vectors' own shape and has its test).
const List<(String, String?)> _slots = [
  ('boolean', null),
  ('string', null),
  ('bytes', null),
  ('uuid', null),
  ('uri', null),
  ('date', null),
  ('time', null),
  ('datetime', null),
  ('duration', null),
  ('list', 'list<int32>'),
  ('list', 'list<string>'),
  ('map', 'map<int32>'),
  ('map', 'map<string>'),
  ('nullable', 'nullable<string>'),
  ('nullable', 'nullable<boolean>'),
  ('list', 'list<nullable<uuid>>'),
  ('map', 'map<list<datetime>>'),
];

/// A text alphabet per slot, so that the random JSON reaches past the first token.
const Map<String, String> _alphabets = {
  'boolean': 'truefalsn"',
  'string': 'ab\\"/ubfnrt0189\u0001\u001fé',
  'bytes': 'QUJDQQ==AB+/-_= "',
  'uuid': '0123456789abcdefABCDEF-" ',
  'uri': 'ab:/?#@[]%1.-\\"é ',
  'date': '0123456789-"',
  'time': '0123456789:."',
  'datetime': '0123456789-:.TZtz+"',
  'duration': '0123456789-+.eE"',
  'list': '[],0123456789-"abtrufalsn.eE{}:',
  'map': '{}[],:0123456789"abéＡ-',
  'nullable': 'nulltruefals"ab01',
};

/// The kinds whose canonical form is too specific for random bytes to hit; the mutation tests,
/// which start from goldens, reach their accepted values.
const Set<String> _hopeless = {
  'boolean',
  'uuid',
  'uri',
  'date',
  'time',
  'datetime',
  'nullable<boolean>',
};

String _alphabet(String kind) => _alphabets[kind]!;

void _checkMsgPack(String label, KindCodec codec, Uint8List bytes) {
  final read = codec.fromMsgPack(bytes);
  if (read.value == null) {
    if (read.reason == WireReason.none) {
      fail('$label ${bytesToHex(bytes)}: refused without a reason');
    }
    return;
  }
  final written = codec.toMsgPack(read.value!);
  if (written.reason != WireReason.none ||
      bytesToHex(written.bytes!) != bytesToHex(bytes)) {
    fail(
      '$label ${bytesToHex(bytes)}: accepted a second form (wrote ${written.bytes == null ? written.reason.code : bytesToHex(written.bytes!)})',
    );
  }
}

void _checkJson(String label, KindCodec codec, Uint8List bytes) {
  final read = codec.fromJson(bytes);
  if (read.value == null) {
    if (read.reason == WireReason.none) {
      fail(
        '$label ${utf8.decode(bytes, allowMalformed: true)}: refused without a reason',
      );
    }
    return;
  }
  final written = codec.toJson(read.value!);
  if (written.reason != WireReason.none ||
      bytesToHex(written.bytes!) != bytesToHex(bytes)) {
    fail(
      '$label ${utf8.decode(bytes, allowMalformed: true)}: accepted a second form (wrote ${written.bytes == null ? written.reason.code : utf8.decode(written.bytes!)})',
    );
  }
}

/// The single-byte mutations of [original] that the fuzz tries at [position].
Iterable<Uint8List> _mutations(Uint8List original, int position) sync* {
  for (var bit = 0; bit < 8; bit++) {
    yield Uint8List.fromList(original)..[position] ^= 1 << bit;
  }
  for (final byte in const [
    0x00,
    0x22,
    0x5c,
    0x7f,
    0x80,
    0xc0,
    0xff,
    0x30,
    0x2d,
    0x20,
  ]) {
    yield Uint8List.fromList(original)..[position] = byte;
  }
  yield Uint8List.fromList([
    ...original.sublist(0, position),
    ...original.sublist(position + 1),
  ]);
  yield Uint8List.fromList([
    ...original.sublist(0, position),
    0x30,
    ...original.sublist(position),
  ]);
}

void main() {
  late List<VectorCase> goldens;

  setUpAll(() async {
    final file = await VectorFile.load(await openSpecSource(), 'wire.json');
    goldens = [
      for (final vector in file.cases)
        if (vector.expect == 'golden' && vector.slot != 'list<json>') vector,
    ];
  });

  test('MessagePack: random bytes are never accepted in a form the writer would not write', () {
    final random = Random(51);
    const markers = [
      0x90,
      0x91,
      0x9f,
      0xdc,
      0xdd,
      0x80,
      0x81,
      0xde,
      0xdf,
      0xa0,
      0xa5,
      0xbf,
      0xd9,
      0xda,
      0xdb, //
      0xc0,
      0xc2,
      0xc3,
      0xc4,
      0xc5,
      0xc6,
      0xd8,
      0xd7,
      0xcc,
      0xd0,
      0x01,
      0xaa,
      0xaf,
      0xbb,
    ];
    for (final (kind, slot) in _slots) {
      final codec = slotCodec(kind, slot)!;
      var accepted = 0;
      for (var i = 0; i < 60000; i++) {
        final length = 1 + random.nextInt(i.isEven ? 12 : 40);
        final bytes = Uint8List(length);
        for (var j = 0; j < length; j++) {
          bytes[j] = random.nextInt(256);
        }
        if (i % 3 != 0) {
          bytes[0] = markers[random.nextInt(markers.length)];
        }
        if (i % 5 == 0 && length > 1) {
          bytes[1] = (slot ?? kind).contains('uuid')
              ? 0x11
              : random.nextInt(64) + 0x20;
        }
        _checkMsgPack(slot ?? kind, codec, bytes);
        if (codec.fromMsgPack(bytes).value != null) {
          accepted++;
        }
      }
      if (!_hopeless.contains(slot ?? kind)) {
        expect(
          accepted,
          greaterThan(0),
          reason: '${slot ?? kind}: the fuzz reached no accepted value',
        );
      }
    }
  });

  test('JSON: random texts are never accepted in a form the writer would not write', () {
    final random = Random(52);
    for (final (kind, slot) in _slots) {
      final codec = slotCodec(kind, slot)!;
      final alphabet = _alphabet(kind);
      var accepted = 0;
      for (var i = 0; i < 60000; i++) {
        final length = 1 + random.nextInt(i.isEven ? 10 : 36);
        final text = String.fromCharCodes([
          for (var j = 0; j < length; j++)
            alphabet.codeUnitAt(random.nextInt(alphabet.length)),
        ]);
        final bytes = Uint8List.fromList(utf8.encode(text));
        _checkJson(slot ?? kind, codec, bytes);
        if (codec.fromJson(bytes).value != null) {
          accepted++;
        }
      }
      if (!_hopeless.contains(slot ?? kind)) {
        expect(
          accepted,
          greaterThan(0),
          reason: '${slot ?? kind}: the fuzz reached no accepted text',
        );
      }
    }
  });

  test('every single-byte mutation of a MessagePack golden is refused or the same bytes again', () {
    expect(goldens, isNotEmpty);
    var tried = 0;
    var accepted = 0;
    for (final vector in goldens) {
      final codec = slotCodec(vector.kind, vector.slot)!;
      final original = hexToBytes(vector.msgpack!);
      for (var position = 0; position < original.length; position++) {
        for (final mutated in _mutations(original, position)) {
          _checkMsgPack(vector.id, codec, mutated);
          tried++;
          if (codec.fromMsgPack(mutated).value != null) {
            accepted++;
          }
        }
      }
    }
    expect(tried, greaterThan(20000));
    expect(accepted, greaterThan(500));
  });

  test('every single-byte mutation of a JSON golden is refused or the same text again', () {
    var tried = 0;
    var accepted = 0;
    for (final vector in goldens) {
      final codec = slotCodec(vector.kind, vector.slot)!;
      final original = Uint8List.fromList(utf8.encode(vector.json!));
      for (var position = 0; position < original.length; position++) {
        for (final mutated in _mutations(original, position)) {
          _checkJson(vector.id, codec, mutated);
          tried++;
          if (codec.fromJson(mutated).value != null) {
            accepted++;
          }
        }
      }
    }
    expect(tried, greaterThan(20000));
    expect(accepted, greaterThan(500));
  });

  test('random lists and maps of strings round trip on both wires, keys sorted by UTF-8 bytes', () {
    final random = Random(53);
    final list = slotCodec('list', 'list<string>')!;
    final map = slotCodec('map', 'map<string>')!;
    String randomString() => String.fromCharCodes([
      for (var i = random.nextInt(6); i > 0; i--)
        switch (random.nextInt(4)) {
          0 => random.nextInt(0x80),
          1 => 0x80 + random.nextInt(0x700),
          2 => 0xe000 + random.nextInt(0x1000),
          _ => 0x10000 + random.nextInt(0x1000),
        },
    ]);
    for (var i = 0; i < 3000; i++) {
      final items = <Object>[
        for (var j = random.nextInt(20); j > 0; j--) randomString(),
      ];
      final writtenList = list.toMsgPack(items).bytes!;
      expect(list.same(list.fromMsgPack(writtenList).value!, items), isTrue);
      final jsonList = list.toJson(items).bytes!;
      expect(list.same(list.fromJson(jsonList).value!, items), isTrue);
      final keys = {
        for (var j = random.nextInt(12); j > 0; j--) randomString(),
      }.toList()..sort(MapKeyOrder.compare);
      final value = MapValue([for (final key in keys) (key, randomString())]);
      final mapMsgPack = map.toMsgPack(value);
      expect(mapMsgPack.reason, WireReason.none);
      expect(
        map.same(map.fromMsgPack(mapMsgPack.bytes!).value!, value),
        isTrue,
      );
      final mapJson = map.toJson(value);
      expect(map.same(map.fromJson(mapJson.bytes!).value!, value), isTrue);
      // Keys out of order are refused on write, and the writer wrote nothing for them.
      if (keys.length > 1) {
        final swapped = MapValue([
          (keys[1], 'x'),
          (keys[0], 'y'),
          ...[for (var j = 2; j < keys.length; j++) (keys[j], 'z')],
        ]);
        expect(map.toMsgPack(swapped).reason, WireReason.unsortedKey);
        expect(map.toJson(swapped).reason, WireReason.unsortedKey);
      }
    }
  });
}
