// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-011, 510, 511, 550, 600, 601: lists, maps, nullables and the limits, on both wires.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/kind_codecs.dart';
import 'support/slot_codecs.dart';

KindCodec _slot(String slot) => slotCodec('list', slot)!;

WireReason _msgPackReason(KindCodec codec, String hex) =>
    codec.fromMsgPack(hexToBytes(hex)).reason;

WireReason _jsonReason(KindCodec codec, String text) =>
    codec.fromJson(Uint8List.fromList(utf8.encode(text))).reason;

/// The body of a list of [count] zero items: the header, then one `00` each.
String _listBody(int count, String header) => header + '00' * count;

void main() {
  test('list headers are the shortest at every boundary, and any longer header is refused', () {
    final codec = _slot('list<int32>');
    final headers = {
      0: '90',
      1: '91',
      15: '9f',
      16: 'dc0010',
      255: 'dc00ff',
      256: 'dc0100',
      65535: 'dcffff',
      65536: 'dd00010000',
    };
    for (final entry in headers.entries) {
      final value = List<Object>.filled(entry.key, 0);
      final written = codec.toMsgPack(value);
      expect(written.reason, WireReason.none);
      expect(bytesToHex(written.bytes!), _listBody(entry.key, entry.value));
      final read = codec.fromMsgPack(written.bytes!);
      expect(read.reason, WireReason.none);
      expect((read.value! as List<Object>).length, entry.key);
    }
    // The next longer header for the same count is non-shortest.
    for (final entry in {
      0: ['dc0000', 'dd00000000'],
      1: ['dc0001', 'dd00000001'],
      15: ['dc000f', 'dd0000000f'],
      16: ['dd00000010'],
      255: ['dd000000ff'],
      65535: ['dd0000ffff'],
    }.entries) {
      for (final header in entry.value) {
        expect(
          _msgPackReason(codec, _listBody(entry.key, header)),
          WireReason.nonShortest,
          reason: '${entry.key} in $header',
        );
      }
    }
  });

  test('a count larger than the bytes left is under-read before anything is allocated', () {
    final list = _slot('list<int32>');
    final map = slotCodec('map', 'map<int32>')!;
    expect(_msgPackReason(list, 'ddffffffff01'), WireReason.underRead);
    expect(_msgPackReason(list, 'dcffff0102'), WireReason.underRead);
    expect(_msgPackReason(list, '9301'), WireReason.underRead);
    expect(_msgPackReason(list, '90'), WireReason.none);
    // A map entry needs two bytes: three bytes left cannot hold two entries.
    expect(_msgPackReason(map, '82a16101'), WireReason.underRead);
    expect(_msgPackReason(map, 'dfffffffff'), WireReason.underRead);
    expect(_msgPackReason(map, '81a16101'), WireReason.none);
    // A str, bin whose length passes the body is under-read as well.
    final string = slotCodec('string', null)!;
    expect(_msgPackReason(string, 'dbffffffff61'), WireReason.underRead);
    expect(_msgPackReason(string, 'da010061'), WireReason.underRead);
    final bytes = slotCodec('bytes', null)!;
    expect(_msgPackReason(bytes, 'c6ffffffff61'), WireReason.underRead);
  });

  test('str and bin headers are the shortest at every boundary', () {
    final string = slotCodec('string', null)!;
    final bytes = slotCodec('bytes', null)!;
    final stringHeaders = {
      0: 'a0',
      31: 'bf',
      32: 'd920',
      255: 'd9ff',
      256: 'da0100',
      65535: 'daffff',
      65536: 'db00010000',
    };
    for (final entry in stringHeaders.entries) {
      final written = string.toMsgPack('a' * entry.key).bytes!;
      expect(
        bytesToHex(written.sublist(0, written.length - entry.key)),
        entry.value,
      );
      expect(string.fromMsgPack(written).reason, WireReason.none);
    }
    for (final entry in {
      0: ['d900', 'da0000', 'db00000000'],
      31: ['d91f', 'da001f', 'db0000001f'],
      32: ['da0020', 'db00000020'],
      255: ['da00ff', 'db000000ff'],
      65535: ['db0000ffff'],
    }.entries) {
      for (final header in entry.value) {
        expect(
          _msgPackReason(string, header + '61' * entry.key),
          WireReason.nonShortest,
          reason: '${entry.key} in $header',
        );
      }
    }
    for (final entry in {
      0: ['c50000', 'c600000000'],
      255: ['c500ff', 'c6000000ff'],
      65535: ['c60000ffff'],
    }.entries) {
      for (final header in entry.value) {
        expect(
          _msgPackReason(bytes, header + '61' * entry.key),
          WireReason.nonShortest,
          reason: '${entry.key} in $header',
        );
      }
    }
  });

  test('JSON lists and maps have no whitespace, no trailing comma and no missing comma', () {
    final list = _slot('list<int32>');
    final map = slotCodec('map', 'map<int32>')!;
    expect(_jsonReason(list, '[1,2,3]'), WireReason.none);
    expect(_jsonReason(list, '[]'), WireReason.none);
    for (final text in [
      '[1, 2]',
      '[ 1]',
      '[1 ]',
      '[1,]',
      '[,1]',
      '[1 2]',
      '[1,,2]',
      '[1',
      '[1,',
      '[',
      ']',
      '[1]]',
      '[1]x',
      ' [1]',
      '[1] ',
    ]) {
      final reason = _jsonReason(list, text);
      expect(reason, isNot(WireReason.none), reason: text);
    }
    expect(_jsonReason(list, '[1'), WireReason.underRead);
    expect(_jsonReason(list, '[1,'), WireReason.underRead);
    expect(_jsonReason(list, '['), WireReason.underRead);
    expect(_jsonReason(list, '[1,]'), WireReason.syntax);
    expect(_jsonReason(list, '[1 2]'), WireReason.syntax);
    expect(_jsonReason(list, '[1]x'), WireReason.syntax);
    expect(_jsonReason(list, '{}'), WireReason.wrongType);
    expect(_jsonReason(list, '"a"'), WireReason.wrongType);
    expect(_jsonReason(list, 'null'), WireReason.nullNotAllowed);
    expect(_jsonReason(map, '{"a":1,"b":2}'), WireReason.none);
    for (final text in [
      '{"a":1,}',
      '{"a" :1}',
      '{"a": 1}',
      '{a:1}',
      '{"a"1}',
      '{1:1}',
      '{"a":1 "b":2}',
      '{"a":}',
      '{"a"}',
      '{"a":1',
    ]) {
      expect(_jsonReason(map, text), isNot(WireReason.none), reason: text);
    }
    expect(_jsonReason(map, '{"a"'), WireReason.underRead);
    expect(_jsonReason(map, '{"a":'), WireReason.underRead);
    expect(_jsonReason(map, '{1:1}'), WireReason.syntax);
    expect(_jsonReason(map, '[]'), WireReason.wrongType);
  });

  test(
    'map keys: duplicates and order are judged per level, on both wires',
    () {
      final map = slotCodec('map', 'map<int32>')!;
      expect(_msgPackReason(map, '82a16101a16102'), WireReason.duplicateKey);
      expect(_msgPackReason(map, '82a16201a16102'), WireReason.unsortedKey);
      expect(_msgPackReason(map, '82a16101a16202'), WireReason.none);
      expect(
        _msgPackReason(map, '82a0 01a16102'.replaceAll(' ', '')),
        WireReason.none,
      );
      expect(_jsonReason(map, '{"a":1,"a":2}'), WireReason.duplicateKey);
      expect(_jsonReason(map, '{"b":1,"a":2}'), WireReason.unsortedKey);
      expect(_jsonReason(map, '{"":1,"a":2}'), WireReason.none);
      expect(_jsonReason(map, '{"a":1,"":2}'), WireReason.unsortedKey);
      // A key with an escape is compared by its characters.
      expect(_jsonReason(map, r'{"a":1,"a\n":2}'), WireReason.none);
      expect(_jsonReason(map, r'{"a\n":1,"a":2}'), WireReason.unsortedKey);
      // A key that is not a string.
      expect(_msgPackReason(map, '810101'), WireReason.wrongType);
      expect(_msgPackReason(map, '81c001'), WireReason.nullNotAllowed);
      expect(_msgPackReason(map, '81c401'), WireReason.wrongType);
      // The previous key belongs to its own map: a map of lists reads and writes back unchanged.
      final nested = slotCodec('map', 'map<list<int32>>')!;
      const value = MapValue([
        ('a', <Object>[1, 2]),
        ('b', <Object>[]),
        ('c', <Object>[3]),
      ]);
      final msgPack = nested.toMsgPack(value).bytes!;
      expect(
        bytesToHex(msgPack),
        '83a1619201 02a16290a1639103'.replaceAll(' ', ''),
      );
      expect(nested.same(nested.fromMsgPack(msgPack).value!, value), isTrue);
      final json = nested.toJson(value).bytes!;
      expect(utf8.decode(json), '{"a":[1,2],"b":[],"c":[3]}');
      expect(nested.same(nested.fromJson(json).value!, value), isTrue);
    },
  );

  test('nested maps and lists keep their own previous key', () {
    final writer = MessagePackWriter();
    expect(writer.writeMapHeader(2), WireReason.none);
    expect(writer.writeMapKey('b'), WireReason.none);
    expect(writer.writeMapHeader(2), WireReason.none);
    expect(writer.writeMapKey('a'), WireReason.none);
    writer.writeInt32(1);
    expect(writer.writeMapKey('c'), WireReason.none);
    writer
      ..writeInt32(2)
      ..endContainer();
    // 'a' sorts before 'b', but it opens a new entry of the outer map after the key 'b'.
    expect(writer.writeMapKey('a'), WireReason.unsortedKey);
    expect(writer.writeMapKey('b'), WireReason.duplicateKey);
    expect(writer.writeMapKey('c'), WireReason.none);
    expect(writer.writeArrayHeader(1), WireReason.none);
    writer
      ..writeInt32(3)
      ..endContainer()
      ..endContainer();
    final bytes = writer.toBytes();
    final reader = MessagePackReader(bytes);
    expect(reader.readMapHeader(), 2);
    expect(reader.readMapKey(), 'b');
    expect(reader.readMapHeader(), 2);
    expect(reader.readMapKey(), 'a');
    expect(reader.readInt32(), 1);
    expect(reader.readMapKey(), 'c');
    expect(reader.readInt32(), 2);
    reader.endContainer();
    expect(reader.readMapKey(), 'c');
    expect(reader.readArrayHeader(), 1);
    expect(reader.readInt32(), 3);
    reader
      ..endContainer()
      ..endContainer();
    expect(reader.finish(), WireReason.none);

    final json = JsonWriter();
    expect(json.writeObjectStart(), WireReason.none);
    expect(json.writeMapKey('b'), WireReason.none);
    expect(json.writeObjectStart(), WireReason.none);
    expect(json.writeMapKey('a'), WireReason.none);
    json.writeInt32(1);
    expect(json.writeMapKey('c'), WireReason.none);
    json
      ..writeInt32(2)
      ..writeObjectEnd();
    expect(json.writeMapKey('a'), WireReason.unsortedKey);
    expect(json.writeMapKey('c'), WireReason.none);
    expect(json.writeArrayStart(), WireReason.none);
    json
      ..writeInt32(3)
      ..writeArrayEnd()
      ..writeObjectEnd();
    expect(json.toText(), '{"b":{"a":1,"c":2},"c":[3]}');
    final jsonReader = JsonReader(json.toBytes());
    expect(jsonReader.readObjectStart(), isTrue);
    expect(jsonReader.readMapKey(), 'b');
    expect(jsonReader.readObjectStart(), isTrue);
    expect(jsonReader.readMapKey(), 'a');
    expect(jsonReader.readInt32(), 1);
    expect(jsonReader.readObjectNext(), isTrue);
    expect(jsonReader.readMapKey(), 'c');
    expect(jsonReader.readInt32(), 2);
    expect(jsonReader.readObjectNext(), isFalse);
    expect(jsonReader.readObjectNext(), isTrue);
    expect(jsonReader.readMapKey(), 'c');
    expect(jsonReader.readArrayStart(), isTrue);
    expect(jsonReader.readInt32(), 3);
    expect(jsonReader.readArrayNext(), isFalse);
    expect(jsonReader.readObjectNext(), isFalse);
    expect(jsonReader.finish(), WireReason.none);
  });

  test('64 nested lists are legal and 65 are refused, before the 65th level is read, on both wires', () {
    final codec = _slot('list<json>');
    for (final levels in [1, 2, 63, 64]) {
      final value = NestedTree(levels, isMap: false);
      final msgPack = codec.toMsgPack(value);
      expect(msgPack.reason, WireReason.none, reason: '$levels');
      expect(codec.fromMsgPack(msgPack.bytes!).reason, WireReason.none);
      final json = codec.toJson(value);
      expect(json.reason, WireReason.none);
      expect(utf8.decode(json.bytes!), '[' * levels + ']' * levels);
      expect(codec.fromJson(json.bytes!).reason, WireReason.none);
    }
    // The 65th level is refused whatever the bytes after its header (OT-WIRE-600).
    expect(
      codec.toMsgPack(const NestedTree(65, isMap: false)).reason,
      WireReason.depth,
    );
    expect(
      codec.toJson(const NestedTree(65, isMap: false)).reason,
      WireReason.depth,
    );
    expect(_msgPackReason(codec, '91' * 64 + '90'), WireReason.depth);
    expect(_msgPackReason(codec, '91' * 70), WireReason.depth);
    expect(_msgPackReason(codec, '91' * 63 + '90'), WireReason.none);
    expect(_jsonReason(codec, '[' * 65 + ']' * 65), WireReason.depth);
    expect(_jsonReason(codec, '[' * 70), WireReason.depth);
    expect(_jsonReason(codec, '[' * 64 + ']' * 64), WireReason.none);
    final reader = MessagePackReader(hexToBytes('91' * 70));
    for (var i = 0; i < 64; i++) {
      expect(reader.readArrayHeader(), 1);
    }
    expect(reader.readArrayHeader(), isNull);
    expect(reader.reason, WireReason.depth);
    // A map is a level as well, and so are lists inside maps.
    final writer = MessagePackWriter();
    for (var i = 0; i < 32; i++) {
      expect(writer.writeMapHeader(1), WireReason.none);
      expect(writer.writeMapKey('k'), WireReason.none);
      expect(writer.writeArrayHeader(1), WireReason.none);
    }
    expect(writer.writeArrayHeader(0), WireReason.depth);
    expect(writer.writeMapHeader(0), WireReason.depth);
    final length = writer.length;
    expect(writer.writeArrayHeader(0), WireReason.depth);
    expect(
      writer.length,
      length,
      reason: 'nothing is written for the 65th level',
    );
    // The same on JSON: the 65th container is refused where it opens, with no separator, no key
    // and no bracket written (OT-WIRE-604), an empty one included.
    final jsonWriter = JsonWriter();
    for (var i = 0; i < 32; i++) {
      expect(jsonWriter.writeObjectStart(), WireReason.none);
      expect(jsonWriter.writeMapKey('k'), WireReason.none);
      expect(jsonWriter.writeArrayStart(), WireReason.none);
      expect(jsonWriter.writeInt32(1), WireReason.none);
    }
    final jsonLength = jsonWriter.length;
    expect(jsonWriter.writeArrayStart(), WireReason.depth);
    expect(jsonWriter.writeObjectStart(), WireReason.depth);
    expect(
      jsonWriter.length,
      jsonLength,
      reason: 'nothing is written for the 65th level',
    );
  });

  test('the readers and writers refuse container misuse as a caller bug, not as an input', () {
    final reader = MessagePackReader(hexToBytes('00'));
    expect(reader.endContainer, throwsStateError);
    expect(reader.readMapKey, throwsStateError);
    final writer = MessagePackWriter();
    expect(writer.endContainer, throwsStateError);
    expect(() => writer.writeMapKey('a'), throwsStateError);
    expect(() => writer.writeArrayHeader(-1), throwsRangeError);
    expect(() => writer.writeArrayHeader(0x100000000), throwsRangeError);
    final jsonReader = JsonReader(Uint8List.fromList(utf8.encode('1')));
    expect(jsonReader.readMapKey, throwsStateError);
    final json = JsonWriter();
    expect(json.writeArrayEnd, throwsStateError);
    expect(json.writeObjectEnd, throwsStateError);
    expect(() => json.writeMapKey('a'), throwsStateError);
  });

  test('null is refused in every slot that is not nullable, with the same reason on both wires', () {
    final readers = <String, Object? Function(MessagePackReader)>{
      'int8': (r) => r.readInt8(),
      'uint64': (r) => r.readUint64(),
      'int128': (r) => r.readInt128(),
      'binary64': (r) => r.readBinary64(),
      'decimal128': (r) => r.readDecimal128(),
      'boolean': (r) => r.readBoolean(),
      'string': (r) => r.readString(),
      'bytes': (r) => r.readBytes(),
      'uuid': (r) => r.readUuid(),
      'uri': (r) => r.readUri(),
      'date': (r) => r.readDate(),
      'time': (r) => r.readTime(),
      'datetime': (r) => r.readDateTime(),
      'array': (r) => r.readArrayHeader(),
      'map': (r) => r.readMapHeader(),
    };
    for (final entry in readers.entries) {
      final reader = MessagePackReader(hexToBytes('c0'));
      expect(entry.value(reader), isNull, reason: entry.key);
      expect(reader.reason, WireReason.nullNotAllowed, reason: entry.key);
    }
    final jsonReaders = <String, Object? Function(JsonReader)>{
      'int8': (r) => r.readInt8(),
      'uint64': (r) => r.readUint64(),
      'binary64': (r) => r.readBinary64(),
      'decimal128': (r) => r.readDecimal128(),
      'boolean': (r) => r.readBoolean(),
      'string': (r) => r.readString(),
      'bytes': (r) => r.readBytes(),
      'uuid': (r) => r.readUuid(),
      'uri': (r) => r.readUri(),
      'date': (r) => r.readDate(),
      'time': (r) => r.readTime(),
      'datetime': (r) => r.readDateTime(),
      'array': (r) => r.readArrayStart(),
      'object': (r) => r.readObjectStart(),
    };
    for (final entry in jsonReaders.entries) {
      final reader = JsonReader(Uint8List.fromList(utf8.encode('null')));
      expect(entry.value(reader), isNull, reason: entry.key);
      expect(reader.reason, WireReason.nullNotAllowed, reason: entry.key);
    }
  });

  test('nullable: nil is the only null, nothing nests, and the inner reader judges the rest', () {
    final codec = slotCodec('nullable', 'nullable<string>')!;
    expect(bytesToHex(codec.toMsgPack(NullValue.instance).bytes!), 'c0');
    expect(utf8.decode(codec.toJson(NullValue.instance).bytes!), 'null');
    expect(codec.fromMsgPack(hexToBytes('c0')).value, NullValue.instance);
    expect(
      codec.fromJson(Uint8List.fromList(utf8.encode('null'))).value,
      NullValue.instance,
    );
    expect(_msgPackReason(codec, 'c0c0'), WireReason.trailingBytes);
    expect(_msgPackReason(codec, ''), WireReason.underRead);
    expect(_jsonReason(codec, ''), WireReason.underRead);
    expect(_jsonReason(codec, 'nul'), WireReason.underRead);
    expect(_jsonReason(codec, 'nulL'), WireReason.syntax);
    expect(_jsonReason(codec, 'nullx'), WireReason.syntax);
    expect(_jsonReason(codec, 'none'), WireReason.syntax);
    expect(_jsonReason(codec, '0'), WireReason.wrongType);
    expect(_msgPackReason(codec, 'c1'), WireReason.syntax);
    expect(_msgPackReason(codec, 'c2'), WireReason.wrongType);
    // An empty string and an empty list are not null.
    expect(codec.fromMsgPack(hexToBytes('a0')).value, '');
    expect(codec.fromJson(Uint8List.fromList(utf8.encode('""'))).value, '');
    final list = slotCodec('list', 'list<nullable<string>>')!;
    final value =
        list.fromMsgPack(hexToBytes('93c0a0a161')).value! as List<Object>;
    expect(value, [NullValue.instance, '', 'a']);
    expect(utf8.decode(list.toJson(value).bytes!), '[null,"","a"]');
  });

  test(
    'a token of another type is refused with wrong-type in every typed slot',
    () {
      final int32 = _slot('list<int32>');
      expect(_msgPackReason(int32, '91a161'), WireReason.wrongType);
      expect(_msgPackReason(int32, '91c3'), WireReason.wrongType);
      expect(_msgPackReason(int32, '9190'), WireReason.wrongType);
      expect(_msgPackReason(int32, '9180'), WireReason.wrongType);
      expect(_msgPackReason(int32, '91c40161'), WireReason.wrongType);
      expect(_msgPackReason(int32, '91ca00000000'), WireReason.wrongType);
      expect(_jsonReason(int32, '["1"]'), WireReason.wrongType);
      expect(_jsonReason(int32, '[true]'), WireReason.wrongType);
      expect(_jsonReason(int32, '[[]]'), WireReason.wrongType);
      expect(_jsonReason(int32, '[{}]'), WireReason.wrongType);
      expect(_jsonReason(int32, '[1.0]'), WireReason.nonCanonicalText);
      final strings = _slot('list<string>');
      expect(_msgPackReason(strings, '9101'), WireReason.wrongType);
      expect(_msgPackReason(strings, '91c40161'), WireReason.wrongType);
      expect(_jsonReason(strings, '[1]'), WireReason.wrongType);
      expect(_jsonReason(strings, '[null]'), WireReason.nullNotAllowed);
      expect(_jsonReason(strings, '[false]'), WireReason.wrongType);
    },
  );

  test('WireEnums judges enums against the declared values and flags against their union', () {
    const declared = [0, 1, 2, 4];
    for (final value in declared) {
      expect(WireEnums.checkEnum(value, declared), WireReason.none);
    }
    for (final value in [-1, 3, 5, 8, 1 << 40]) {
      expect(WireEnums.checkEnum(value, declared), WireReason.undeclaredEnum);
    }
    expect(WireEnums.checkEnum(0, const []), WireReason.undeclaredEnum);
    for (var value = 0; value < 8; value++) {
      expect(WireEnums.checkFlags(value, declared), WireReason.none);
    }
    for (final value in [8, 9, 16, 255, -1]) {
      expect(WireEnums.checkFlags(value, declared), WireReason.flagsMask);
    }
    expect(WireEnums.checkFlags(0, const []), WireReason.none);
    expect(WireEnums.checkFlags(1, const []), WireReason.flagsMask);
    // A uint64 pattern with the top bit set is judged as a pattern.
    const top = [1, 1 << 63];
    expect(WireEnums.checkFlags(1 << 63, top), WireReason.none);
    expect(WireEnums.checkFlags(1 << 62, top), WireReason.flagsMask);
    expect(WireEnums.checkEnum(1 << 63, top), WireReason.none);
  });

  test('a duration is an int64 count of microseconds in the int family and in integer text', () {
    final codec = slotCodec('duration', null)!;
    for (final micros in [
      0,
      1,
      -1,
      127,
      128,
      -32,
      -33,
      1000000,
      -9223372036854775808,
      9223372036854775807,
    ]) {
      final value = Duration(microseconds: micros);
      final msgPack = codec.toMsgPack(value);
      expect(codec.fromMsgPack(msgPack.bytes!).value, value);
      final json = codec.toJson(value);
      expect(utf8.decode(json.bytes!), micros.toString());
      expect(codec.fromJson(json.bytes!).value, value);
    }
    expect(_jsonReason(codec, '9223372036854775808'), WireReason.range);
    expect(_jsonReason(codec, '-9223372036854775809'), WireReason.range);
    expect(_jsonReason(codec, '1.0'), WireReason.nonCanonicalText);
    expect(_jsonReason(codec, '1e3'), WireReason.nonCanonicalText);
    expect(_jsonReason(codec, '"PT1S"'), WireReason.wrongType);
    expect(_jsonReason(codec, '"00:00:01"'), WireReason.wrongType);
    expect(_msgPackReason(codec, 'cf8000000000000000'), WireReason.range);
    expect(
      () => WireDuration.fromNanoseconds(BigInt.from(1500)),
      throwsA(
        isA<WireException>().having(
          (e) => e.reason,
          'reason',
          WireReason.subMicrosecond,
        ),
      ),
    );
  });
}
