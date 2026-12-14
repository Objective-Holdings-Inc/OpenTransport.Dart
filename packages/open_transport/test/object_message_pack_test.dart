// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The MessagePack object and union primitives (OT-WIRE-520, 521, 530, 531, 600 to 604, design lock D19),
// driven by code written by hand in the shape the generator will emit. Every refusal asserts its exact
// reason; the vectors of `objects.json` prove the same rules through the catalog interpreter.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/hand_written.dart';

Uint8List _hex(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

String _hexOf(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final Flat5 _flat5 = Flat5(7, 'x', Float16.fromBits(0x3c00), 5, 'g');

/// Reads the whole body with [read]: the value, or the reason of the refusal.
({T? value, WireReason reason}) _read<T extends Object>(
  String hex,
  T? Function(MessagePackReader) read,
) {
  final reader = MessagePackReader(_hex(hex));
  final value = read(reader);
  if (value == null) {
    return (value: null, reason: reader.reason);
  }
  final reason = reader.finish();
  return reason == WireReason.none
      ? (value: value, reason: reason)
      : (value: null, reason: reason);
}

WireReason _refusal(String hex, Object? Function(MessagePackReader) read) {
  final result = _read<Object>(hex, (r) => read(r));
  expect(result.value, isNull, reason: 'read accepted $hex');
  return result.reason;
}

String _write(WireReason Function(MessagePackWriter) write) {
  final writer = MessagePackWriter();
  expect(write(writer), WireReason.none);
  return _hexOf(writer.toBytes());
}

/// [levels] array headers of one item each, the way a body nests lists.
String _lists(int levels) => '91' * levels;

void main() {
  group('an object of a declared type', () {
    test(
      'is an array of its members in position order, a null member as c0',
      () {
        expect(
          _write((w) => writeFlat5MsgPack(w, _flat5)),
          '9507a178d5183c0005a167',
        );
        expect(
          _write(
            (w) => writeFlat5MsgPack(
              w,
              Flat5(0, null, Float16.fromBits(0), null, ''),
            ),
          ),
          '9500c0d5180000c0a0',
        );
      },
    );

    test('reads back what it wrote, and an empty string is not null', () {
      for (final value in [
        _flat5,
        Flat5(0, null, Float16.fromBits(0), null, ''),
        Flat5(-1, '', Float16.fromBits(0xbc00), 6, 'é'),
      ]) {
        final hex = _write((w) => writeFlat5MsgPack(w, value));
        expect(_read(hex, readFlat5MsgPack).value, value, reason: hex);
      }
    });

    test(
      'a twenty-member object round trips, past the fixarray limit of 15',
      () {
        final value = Wide20(
          [for (var i = 0; i < 10; i++) i * 1000003 - 5],
          [for (var i = 0; i < 10; i++) 'text $i'],
        );
        final hex = _write((w) => writeWide20MsgPack(w, value));
        expect(hex, startsWith('dc0014'));
        expect(_read(hex, readWide20MsgPack).value, value);
      },
    );

    test('16 members use the array 16 header and 15 the fixarray', () {
      for (final (count, header) in [(15, '9f'), (16, 'dc0010')]) {
        final writer = MessagePackWriter();
        expect(writer.writeArrayHeader(count), WireReason.none);
        for (var i = 0; i < count; i++) {
          writer.writeInt32(i);
        }
        writer.endContainer();
        final hex = _hexOf(writer.toBytes());
        expect(hex, startsWith(header));
        final reader = MessagePackReader(writer.toBytes());
        expect(reader.beginObject(count), isTrue);
        for (var i = 0; i < count; i++) {
          expect(reader.readInt32(), i);
        }
        reader.endContainer();
        expect(reader.finish(), WireReason.none);
      }
    });

    test('a type without members is 90', () {
      final writer = MessagePackWriter();
      expect(writer.writeArrayHeader(0), WireReason.none);
      writer.endContainer();
      expect(_hexOf(writer.toBytes()), '90');
      final reader = MessagePackReader(writer.toBytes());
      expect(reader.beginObject(0), isTrue);
      reader.endContainer();
      expect(reader.finish(), WireReason.none);
      expect(
        _refusal('9100', (r) => r.beginObject(0) ? 'read' : null),
        WireReason.unknownMember,
      );
    });

    final refusals = <String, (String, WireReason)>{
      'a map in place of the array': (
        '85a5616c70686101a462657461c0a564656c7461d5183c00a7657073696c6f6ec0a567616d6d61a167',
        WireReason.wrongType,
      ),
      'a body that is no container': ('07', WireReason.wrongType),
      'nil in place of the object': ('c0', WireReason.nullNotAllowed),
      'a byte no token starts with': ('c1', WireReason.syntax),
      'an empty body': ('', WireReason.underRead),
      'one item too few': ('9401c0d5183c00c0', WireReason.missingMember),
      'no items at all': ('90', WireReason.missingMember),
      'one item too many': ('9601c0d5183c00c0a16700', WireReason.unknownMember),
      'an array 16 header for five': (
        'dc000501c0d5183c00c0a167',
        WireReason.nonShortest,
      ),
      'a header that counts more than the bytes left': (
        '9501c0d5183c00c0',
        WireReason.underRead,
      ),
      'an array 32 header that cannot fit the body': (
        'ddffffffff010203',
        WireReason.underRead,
      ),
      'nil at a position that is not nullable': (
        '95c0c0d5183c00c0a167',
        WireReason.nullNotAllowed,
      ),
      'a string at an integer position': (
        '95a131c0d5183c00c0a167',
        WireReason.wrongType,
      ),
      'an ext that marks a hole': (
        '9501c0d5190000c0a167',
        WireReason.extMismatch,
      ),
      'the first fault in the bytes, a wrong type before a bad byte': (
        '95a178c1c1c1',
        WireReason.wrongType,
      ),
      'the first fault in the bytes, a bad byte before a wrong type': (
        '95c1a1780000',
        WireReason.syntax,
      ),
    };
    for (final entry in refusals.entries) {
      test('refuses ${entry.key}', () {
        final (hex, reason) = entry.value;
        expect(_refusal(hex, readFlat5MsgPack), reason, reason: hex);
      });
    }

    test('refuses bytes after the object', () {
      final result = _read('9507a178d5183c0005a16700', readFlat5MsgPack);
      expect(result.value, isNull);
      expect(result.reason, WireReason.trailingBytes);
    });

    test(
      'judges the count after the depth, and reads no member of a short array',
      () {
        // 64 lists are open; the object would be the 65th level, so `depth` comes before the count of
        // five that a two-item array fails.
        final reader = MessagePackReader(_hex('${_lists(64)}920000'));
        for (var i = 0; i < 64; i++) {
          expect(reader.readArrayHeader(), 1);
        }
        expect(reader.beginObject(5), isFalse);
        expect(reader.reason, WireReason.depth);
        final short = MessagePackReader(_hex('9401c0d5183c00c0'));
        expect(short.beginObject(5), isFalse);
        expect(short.reason, WireReason.missingMember);
        expect(short.position, 1, reason: 'no item was read');
      },
    );

    test('a refusal finishes the reader and keeps the first reason', () {
      final reader = MessagePackReader(_hex('9401c0d5183c00c0'));
      expect(readFlat5MsgPack(reader), isNull);
      expect(reader.reason, WireReason.missingMember);
      expect(reader.readInt32(), isNull);
      expect(reader.beginObject(1), isFalse);
      expect(reader.reason, WireReason.missingMember);
    });

    test(
      'an object counts one level; the 64th passes and the 65th is refused',
      () {
        final writer = MessagePackWriter();
        for (var i = 0; i < 63; i++) {
          expect(writer.writeArrayHeader(1), WireReason.none);
        }
        expect(writeFlat5MsgPack(writer, _flat5), WireReason.none);
        final deeper = MessagePackWriter();
        for (var i = 0; i < 64; i++) {
          expect(deeper.writeArrayHeader(1), WireReason.none);
        }
        final length = deeper.length;
        expect(writeFlat5MsgPack(deeper, _flat5), WireReason.depth);
        expect(deeper.length, length, reason: 'a refusal writes nothing');
      },
    );
  });

  group('a union value', () {
    test('is an array of the case tag and the members of the case', () {
      expect(
        _write((w) => writeShapeMsgPack(w, const Circle('c', 5))),
        '9300a16305',
      );
      expect(
        _write((w) => writeShapeMsgPack(w, const Circle(null, 5))),
        '9300c005',
      );
      expect(_write((w) => writeShapeMsgPack(w, const Square(3))), '920103');
    });

    test('reads back each case', () {
      for (final value in const [Circle('c', 5), Circle(null, -1), Square(3)]) {
        final hex = _write((w) => writeShapeMsgPack(w, value));
        expect(_read(hex, readShapeMsgPack).value, value, reason: hex);
      }
    });

    test('a tag above 127 takes the uint 8 form and reads back', () {
      final writer = MessagePackWriter();
      expect(writer.writeUnionStart(200, 0), WireReason.none);
      writer.endContainer();
      expect(_hexOf(writer.toBytes()), '91ccc8');
      final reader = MessagePackReader(writer.toBytes());
      expect(reader.readUnionStart(List<int>.filled(201, 0)), 200);
      reader.endContainer();
      expect(reader.finish(), WireReason.none);
    });

    final refusals = <String, (String, WireReason)>{
      'an empty array': ('90', WireReason.unionTag),
      'a string tag': ('92a6636972636c6501', WireReason.unionTag),
      'a tag that names no case': ('920201', WireReason.unionTag),
      'a negative tag': ('92ff01', WireReason.unionTag),
      'a tag of 2^63 or more': ('92cf800000000000000001', WireReason.unionTag),
      'nil as the tag': ('92c001', WireReason.unionTag),
      'a boolean as the tag': ('92c301', WireReason.unionTag),
      'an array as the tag': ('92900a', WireReason.unionTag),
      'a tag that is not shortest': ('92cc0001', WireReason.nonShortest),
      'a tag that is cut': ('91cc', WireReason.underRead),
      'a byte no token starts with as the tag': ('91c1', WireReason.syntax),
      'one member too few': ('9200c0', WireReason.missingMember),
      'no member at all': ('9100', WireReason.missingMember),
      'one member too many': ('9401030101', WireReason.unknownMember),
      'the map form with \$type': (
        '82a52474797065a6737175617265a47369646501',
        WireReason.wrongType,
      ),
      'nil in place of the union': ('c0', WireReason.nullNotAllowed),
      'a member of the wrong type': ('9201a133', WireReason.wrongType),
    };
    for (final entry in refusals.entries) {
      test('refuses ${entry.key}', () {
        final (hex, reason) = entry.value;
        expect(_refusal(hex, readShapeMsgPack), reason, reason: hex);
      });
    }

    test('counts one level, the members of the case add none', () {
      final writer = MessagePackWriter();
      for (var i = 0; i < 63; i++) {
        expect(writer.writeArrayHeader(1), WireReason.none);
      }
      expect(writeShapeMsgPack(writer, const Square(1)), WireReason.none);
      final deeper = MessagePackWriter();
      for (var i = 0; i < 64; i++) {
        expect(deeper.writeArrayHeader(1), WireReason.none);
      }
      final length = deeper.length;
      expect(writeShapeMsgPack(deeper, const Square(1)), WireReason.depth);
      expect(deeper.length, length);
      final reader = MessagePackReader(_hex('${_lists(64)}920103'));
      for (var i = 0; i < 64; i++) {
        expect(reader.readArrayHeader(), 1);
      }
      expect(readShapeMsgPack(reader), isNull);
      expect(reader.reason, WireReason.depth);
    });

    test('a tag below zero is a bug of the generated code, not a value', () {
      final writer = MessagePackWriter();
      expect(() => writer.writeUnionStart(-1, 1), throwsRangeError);
      expect(writer.length, 0);
    });
  });
}
