// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-513 and 514: a map whose keys are uuids. MessagePack keys are fixext 16 code 0x11, JSON keys
// the canonical lowercase text, entries ascend by the 16 bytes (which is the order of the texts), and
// a key is a `UuidValue` of `package:uuid`.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'support/kind_codecs.dart';

const String _nil = '00000000-0000-0000-0000-000000000000';
const String _one = '00000000-0000-0000-0000-000000000001';
const String _v4 = '123e4567-e89b-42d3-a456-426614174000';
const String _maxSigned = '7fffffff-ffff-ffff-ffff-ffffffffffff';
const String _minNegative = '80000000-0000-0000-0000-000000000000';

String _key(String uuid) => 'd811${uuid.replaceAll('-', '')}';

WireReason _msgPack(String hex) {
  final reader = MessagePackReader(hexToBytes(hex));
  final count = reader.readMapHeader();
  for (var i = 0; count != null && i < count; i++) {
    if (reader.readMapUuidKey() == null || reader.readInt32() == null) {
      break;
    }
  }
  return reader.reason == WireReason.none ? reader.finish() : reader.reason;
}

WireReason _json(String text) {
  final reader = JsonReader(Uint8List.fromList(utf8.encode(text)));
  var more = reader.readObjectStart();
  while (more != null && more) {
    if (reader.readMapUuidKey() == null || reader.readInt32() == null) {
      break;
    }
    more = reader.readObjectNext();
  }
  return reader.reason == WireReason.none ? reader.finish() : reader.reason;
}

/// The keys ascending by their 16 bytes, which is how a writer orders a `Map<UuidValue, V>`.
List<UuidValue> _byBytes(Iterable<UuidValue> keys) =>
    keys.toList()..sort(MapKeyOrder.compareUuid);

/// The text with each letter upper-cased at random: the same uuid, spelled as `UuidValue.raw` allows.
String _randomCase(String text, Random random) => text.splitMapJoin(
  RegExp('[a-f]'),
  onMatch: (m) => random.nextBool() ? m[0]!.toUpperCase() : m[0]!,
);

void main() {
  test('JSON: key order is judged before the colon (OT-WIRE-007, issue 2)', () {
    // The second key is below the first and has no colon after it: the order refusal wins.
    expect(_json('{"$_one":1,"$_nil"2}'), WireReason.unsortedKey);
    expect(_json('{"$_one":1,"$_one"2}'), WireReason.duplicateKey);
    // In order, the missing colon is what is refused.
    expect(_json('{"$_nil":1,"$_one"2}'), isNot(WireReason.unsortedKey));
  });

  test('writer: keys ascend by their bytes; a repeat is duplicate-key, a lower key unsorted-key', () {
    for (final isJson in [false, true]) {
      final msgPack = MessagePackWriter();
      final json = JsonWriter();
      WireReason header() =>
          isJson ? json.writeObjectStart() : msgPack.writeMapHeader(4);
      WireReason key(String uuid) => isJson
          ? json.writeMapUuidKey(UuidValue.raw(uuid))
          : msgPack.writeMapUuidKey(UuidValue.raw(uuid));
      void value() {
        if (isJson) {
          json.writeInt32(1);
        } else {
          msgPack.writeInt32(1);
        }
      }

      expect(header(), WireReason.none);
      expect(key(_nil), WireReason.none);
      value();
      expect(key(_v4), WireReason.none);
      value();
      // The same bytes, however the text was cased, are one key.
      expect(key(_v4.toUpperCase()), WireReason.duplicateKey);
      expect(key(_one), WireReason.unsortedKey);
      // A byte above 0x7f sorts after one below it.
      expect(key(_minNegative), WireReason.none);
      value();
      expect(key(_maxSigned), WireReason.unsortedKey);
      // A value whose text is no uuid is refused and the key before it still counts.
      expect(key('{$_v4}'), WireReason.nonCanonicalText);
      expect(key(_v4), WireReason.unsortedKey);
    }
  });

  test('writer: nothing is written for a refused key, and no open map is a caller bug', () {
    final msgPack = MessagePackWriter();
    expect(
      () => msgPack.writeMapUuidKey(UuidValue.fromString(_nil)),
      throwsStateError,
    );
    expect(msgPack.writeMapHeader(1), WireReason.none);
    final before = msgPack.length;
    expect(
      msgPack.writeMapUuidKey(const UuidValue.raw('not a uuid')),
      WireReason.nonCanonicalText,
    );
    expect(msgPack.length, before);
    final json = JsonWriter();
    expect(
      () => json.writeMapUuidKey(UuidValue.fromString(_nil)),
      throwsStateError,
    );
    expect(json.writeObjectStart(), WireReason.none);
    final jsonBefore = json.length;
    expect(
      json.writeMapUuidKey(const UuidValue.raw('')),
      WireReason.nonCanonicalText,
    );
    expect(json.length, jsonBefore);
  });

  test('a map of random uuid keys round trips on both wires, in the order of the bytes', () {
    final random = Random(16);
    var textOrderDiffered = 0;
    for (var round = 0; round < 300; round++) {
      final map = <UuidValue, int>{};
      final count = random.nextInt(40);
      while (map.length < count) {
        map[UuidValue.fromByteList(
          Uint8List.fromList([
            for (var j = 0; j < 16; j++)
              random.nextInt(3) == 0
                  ? random.nextInt(256)
                  : [0, 0x7f, 0x80, 0xff][random.nextInt(4)],
          ]),
        )] = random.nextInt(
          1000,
        );
      }
      final keys = _byBytes(map.keys);
      // The same keys with the text of each upper-cased at random: one uuid each, sorted by their bytes.
      final mixed = _byBytes([
        for (final key in map.keys)
          UuidValue.raw(_randomCase(key.uuid, random)),
      ]);
      expect(
        [for (final k in mixed) k.uuid.toLowerCase()],
        [for (final k in keys) k.uuid],
      );
      final byText = [...mixed]..sort((a, b) => a.uuid.compareTo(b.uuid));
      if ([for (final k in byText) k.uuid.toLowerCase()].join() !=
          [for (final k in keys) k.uuid].join()) {
        textOrderDiffered++;
      }
      UuidValue lower(UuidValue key) => UuidValue.fromString(key.uuid);

      final msgPack = MessagePackWriter();
      expect(msgPack.writeMapHeader(mixed.length), WireReason.none);
      for (final key in mixed) {
        expect(msgPack.writeMapUuidKey(key), WireReason.none);
        msgPack.writeInt32(map[lower(key)]!);
      }
      msgPack.endContainer();
      final reader = MessagePackReader(msgPack.toBytes());
      final readMap = <UuidValue, int>{};
      final readCount = reader.readMapHeader()!;
      for (var i = 0; i < readCount; i++) {
        final key = reader.readMapUuidKey()!;
        readMap[key] = reader.readInt32()!;
      }
      reader.endContainer();
      expect(reader.finish(), WireReason.none);
      expect(readMap, map);
      expect([...readMap.keys], keys);

      final json = JsonWriter();
      expect(json.writeObjectStart(), WireReason.none);
      for (final key in mixed) {
        expect(json.writeMapUuidKey(key), WireReason.none);
        json.writeInt32(map[lower(key)]!);
      }
      json.writeObjectEnd();
      final jsonReader = JsonReader(json.toBytes());
      final jsonMap = <UuidValue, int>{};
      var more = jsonReader.readObjectStart()!;
      while (more) {
        final key = jsonReader.readMapUuidKey()!;
        jsonMap[key] = jsonReader.readInt32()!;
        more = jsonReader.readObjectNext()!;
      }
      expect(jsonReader.finish(), WireReason.none);
      expect(jsonMap, map);
    }
    // The property is exercised: sorting the text of mixed-case keys does give another order.
    expect(textOrderDiffered, greaterThan(50));
  });

  test('a map with mixed-case keys round trips in the order of the bytes, not of the text', () {
    // The review's failing input: the text 'B0...' sorts before 'a0...', the bytes 0xa0 sort before 0xb0.
    const upper = UuidValue.raw('B0000000-0000-0000-0000-000000000000');
    const lower = UuidValue.raw('a0000000-0000-0000-0000-000000000000');
    final map = {upper: 1, lower: 2};
    final keys = map.keys.toList()..sort(MapKeyOrder.compareUuid);
    expect(keys, [lower, upper]);

    final msgPack = MessagePackWriter();
    expect(msgPack.writeMapHeader(2), WireReason.none);
    for (final key in keys) {
      expect(msgPack.writeMapUuidKey(key), WireReason.none);
      msgPack.writeInt32(map[key]!);
    }
    msgPack.endContainer();
    expect(
      bytesToHex(msgPack.toBytes()),
      '82d811a0${'00' * 15}02d811b0${'00' * 15}01',
    );
    final reader = MessagePackReader(msgPack.toBytes());
    expect(reader.readMapHeader(), 2);
    expect(reader.readMapUuidKey(), UuidValue.fromString(lower.uuid));
    expect(reader.readInt32(), 2);
    expect(reader.readMapUuidKey(), UuidValue.fromString(upper.uuid));
    expect(reader.readInt32(), 1);
    reader.endContainer();
    expect(reader.finish(), WireReason.none);

    final json = JsonWriter();
    expect(json.writeObjectStart(), WireReason.none);
    for (final key in keys) {
      expect(json.writeMapUuidKey(key), WireReason.none);
      json.writeInt32(map[key]!);
    }
    json.writeObjectEnd();
    expect(
      utf8.decode(json.toBytes()),
      '{"a0000000-0000-0000-0000-000000000000":2,"b0000000-0000-0000-0000-000000000000":1}',
    );
    // Sorted by the raw text, the same keys are refused: that is the order a caller must not use.
    final byText = map.keys.toList()..sort((a, b) => a.uuid.compareTo(b.uuid));
    final refused = MessagePackWriter();
    expect(refused.writeMapHeader(2), WireReason.none);
    expect(refused.writeMapUuidKey(byText[0]), WireReason.none);
    expect(refused.writeMapUuidKey(byText[1]), WireReason.unsortedKey);
  });

  test('compareUuid: unsigned bytes, case blind, a text that is no uuid sorts first', () {
    const a = UuidValue.raw('A0000000-0000-0000-0000-000000000000');
    const b = UuidValue.raw('b0000000-0000-0000-0000-000000000000');
    expect(MapKeyOrder.compareUuid(a, b), lessThan(0));
    expect(MapKeyOrder.compareUuid(b, a), greaterThan(0));
    expect(MapKeyOrder.compareUuid(a, UuidValue.fromString(a.uuid)), 0);
    expect(
      MapKeyOrder.compareUuid(
        UuidValue.fromString(_minNegative),
        UuidValue.fromString(_maxSigned),
      ),
      greaterThan(0),
    );
    const bad = UuidValue.raw('not a uuid');
    expect(MapKeyOrder.compareUuid(bad, a), lessThan(0));
    expect(MapKeyOrder.compareUuid(a, bad), greaterThan(0));
    expect(MapKeyOrder.compareUuid(bad, bad), 0);
    // The same uuid twice, in two spellings, is one key: after a sort by bytes the second is a repeat.
    final sorted = [a, UuidValue.fromString(a.uuid)]
      ..sort(MapKeyOrder.compareUuid);
    final writer = MessagePackWriter();
    expect(writer.writeMapHeader(2), WireReason.none);
    expect(writer.writeMapUuidKey(sorted[0]), WireReason.none);
    expect(writer.writeMapUuidKey(sorted[1]), WireReason.duplicateKey);
  });

  test('a key built from uppercase text is written lowercase and reads back unequal (design lock D7)', () {
    const upper = UuidValue.raw('A0000000-0000-0000-0000-000000000000');
    final writer = MessagePackWriter();
    expect(writer.writeUuid(upper), WireReason.none);
    final value = MessagePackReader(writer.toBytes()).readUuid()!;
    expect(value.uuid, 'a0000000-0000-0000-0000-000000000000');
    expect(value, isNot(upper));
    expect(value, UuidValue.fromString(upper.uuid));
  });

  test(
    'a key read equals, and hashes like, the UuidValue of its canonical text',
    () {
      final reader = MessagePackReader(hexToBytes('81${_key(_minNegative)}01'));
      expect(reader.readMapHeader(), 1);
      final key = reader.readMapUuidKey()!;
      expect(key, UuidValue.fromString(_minNegative.toUpperCase()));
      expect(key.hashCode, const UuidValue.raw(_minNegative).hashCode);
      expect({key: 1}[UuidValue.fromString(_minNegative)], 1);
    },
  );

  test('reader: a MessagePack key judged as a uuid is, then by its order', () {
    const zeros = '00000000000000000000000000000000';
    expect(_msgPack('81${_key(_v4)}01'), WireReason.none);
    expect(_msgPack('82${_key(_nil)}01${_key(_v4)}02'), WireReason.none);
    expect(
      _msgPack('83${_key(_nil)}01${_key(_v4)}02${_key(_minNegative)}03'),
      WireReason.none,
    );
    expect(_msgPack('82${_key(_v4)}01${_key(_v4)}02'), WireReason.duplicateKey);
    expect(_msgPack('82${_key(_v4)}01${_key(_nil)}02'), WireReason.unsortedKey);
    expect(
      _msgPack('83${_key(_nil)}01${_key(_v4)}02${_key(_nil)}03'),
      WireReason.unsortedKey,
    );
    expect(
      _msgPack('82${_key(_minNegative)}01${_key(_maxSigned)}02'),
      WireReason.unsortedKey,
    );
    // The key token.
    expect(_msgPack('81d924${hexOfText(_v4)}01'), WireReason.wrongType);
    expect(_msgPack('810101'), WireReason.wrongType);
    expect(_msgPack('81c410${zeros}01'), WireReason.wrongType);
    expect(_msgPack('81c001'), WireReason.nullNotAllowed);
    expect(_msgPack('81c101'), WireReason.syntax);
    expect(_msgPack('81d812${zeros}01'), WireReason.extMismatch);
    expect(_msgPack('81d810${zeros}01'), WireReason.extMismatch);
    expect(_msgPack('81d6ff0000000001'), WireReason.extMismatch);
    expect(_msgPack('81c71011${zeros}01'), WireReason.extMismatch);
    expect(_msgPack('81d711${'00' * 8}01'), WireReason.length);
    expect(_msgPack('81d811${zeros.substring(2)}'), WireReason.underRead);
  });

  test('reader: a JSON key judged as a uuid is, then by its order', () {
    String quoted(String text) => '"$text"';
    expect(_json('{${quoted(_v4)}:1}'), WireReason.none);
    expect(_json('{${quoted(_nil)}:1,${quoted(_v4)}:2}'), WireReason.none);
    expect(
      _json('{${quoted(_nil)}:1,${quoted(_v4)}:2,${quoted(_minNegative)}:3}'),
      WireReason.none,
    );
    expect(
      _json('{${quoted(_v4)}:1,${quoted(_v4)}:2}'),
      WireReason.duplicateKey,
    );
    expect(
      _json('{${quoted(_v4)}:1,${quoted(_nil)}:2}'),
      WireReason.unsortedKey,
    );
    expect(
      _json('{${quoted(_nil)}:1,${quoted(_v4)}:2,${quoted(_nil)}:3}'),
      WireReason.unsortedKey,
    );
    expect(
      _json('{${quoted(_minNegative)}:1,${quoted(_maxSigned)}:2}'),
      WireReason.unsortedKey,
    );
    for (final text in [
      _v4.toUpperCase(),
      '{$_v4}',
      _v4.replaceAll('-', ''),
      'urn:uuid:$_v4',
      '123e45-67e89b-42d3-a456-426614174000',
      '123e4567-e89b-42d3-a456-42661417400g',
      '123e4567-e89b-42d3-a456-42661417400',
      '123e4567-e89b-42d3-a456-4266141740000',
      '',
      r'123e4567-e89b-42d3-a456-42661417400\u0030',
    ]) {
      expect(
        _json('{${quoted(text)}:1}'),
        WireReason.nonCanonicalText,
        reason: text,
      );
    }
    // The key is judged by itself before its order.
    expect(
      _json(
        '{${quoted(_minNegative)}:1,"00000000-0000-0000-0000-00000000000A":2}',
      ),
      WireReason.nonCanonicalText,
    );
    expect(_json('{1:2}'), WireReason.syntax);
    expect(_json('{null:1}'), WireReason.syntax);
    expect(_json('{"$_v4"}'), WireReason.syntax);
    expect(_json('{"$_v4"'), WireReason.underRead);
    expect(_json('[]'), WireReason.wrongType);
  });

  test('reader: no open map is a caller bug', () {
    expect(
      MessagePackReader(hexToBytes('c0')).readMapUuidKey,
      throwsStateError,
    );
    expect(
      JsonReader(Uint8List.fromList(utf8.encode('{}'))).readMapUuidKey,
      throwsStateError,
    );
  });

  test('the key order of the 16 bytes is the order of the texts, in a nested uuid map too', () {
    final writer = MessagePackWriter();
    expect(writer.writeMapHeader(2), WireReason.none);
    expect(writer.writeMapUuidKey(const UuidValue.raw(_v4)), WireReason.none);
    expect(writer.writeMapHeader(2), WireReason.none);
    expect(writer.writeMapUuidKey(UuidValue.fromString(_nil)), WireReason.none);
    writer.writeInt32(1);
    expect(writer.writeMapUuidKey(const UuidValue.raw(_one)), WireReason.none);
    writer
      ..writeInt32(2)
      ..endContainer();
    // The nil uuid sorts before the key of the outer map before it, but the inner map is closed.
    expect(
      writer.writeMapUuidKey(UuidValue.fromString(_nil)),
      WireReason.unsortedKey,
    );
    expect(
      writer.writeMapUuidKey(const UuidValue.raw(_minNegative)),
      WireReason.none,
    );
    writer
      ..writeInt32(3)
      ..endContainer();
    expect(
      bytesToHex(writer.toBytes()),
      '82${_key(_v4)}82${_key(_nil)}01${_key(_one)}02${_key(_minNegative)}03',
    );
  });
}

/// The lowercase hex of the UTF-8 bytes of [text].
String hexOfText(String text) =>
    bytesToHex(Uint8List.fromList(utf8.encode(text)));
