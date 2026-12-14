// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The JSON object, union and `json` tree primitives (OT-WIRE-525, 526, 530, 531, 540, 541), driven
// by code written by hand in the shape the generator will emit. Every refusal asserts its exact reason;
// the vectors of `objects.json` prove the same rules through the catalog interpreter.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/hand_written.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

final Flat5 _flat5 = Flat5(7, 'x', Float16.fromBits(0x3c00), 5, 'g');

/// Reads the whole text with [read]: the value, or the reason of the refusal.
({T? value, WireReason reason}) _read<T extends Object>(
  String text,
  T? Function(JsonReader) read,
) {
  final reader = JsonReader(_bytes(text));
  final value = read(reader);
  if (value == null) {
    return (value: null, reason: reader.reason);
  }
  final reason = reader.finish();
  return reason == WireReason.none
      ? (value: value, reason: reason)
      : (value: null, reason: reason);
}

WireReason _refusal(String text, Object? Function(JsonReader) read) {
  final result = _read<Object>(text, (r) => read(r));
  expect(result.value, isNull, reason: 'read accepted $text');
  return result.reason;
}

String _write(WireReason Function(JsonWriter) write) {
  final writer = JsonWriter();
  expect(write(writer), WireReason.none);
  return writer.toText();
}

void main() {
  group('an object of a declared type', () {
    test('is written in position order, a null member as null', () {
      expect(
        _write((w) => writeFlat5(w, _flat5)),
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
      );
      expect(
        _write(
          (w) => writeFlat5(w, Flat5(0, null, Float16.fromBits(0), null, '')),
        ),
        '{"alpha":0,"beta":null,"delta":0,"epsilon":null,"gamma":""}',
      );
    });

    test('reads back what it wrote, and an empty string is not null', () {
      for (final value in [
        _flat5,
        Flat5(0, null, Float16.fromBits(0), null, ''),
        Flat5(-1, '', Float16.fromBits(0xbc00), 6, 'é'),
      ]) {
        final text = _write((w) => writeFlat5(w, value));
        expect(_read(text, readFlat5).value, value, reason: text);
      }
    });

    final refusals = <String, (String, WireReason)>{
      'missing last member': (
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5}',
        WireReason.missingMember,
      ),
      'an empty object': ('{}', WireReason.missingMember),
      'missing nullable member': (
        '{"alpha":7,"delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.memberOrder,
      ),
      'members in declaration order, not position order': (
        '{"gamma":"g","epsilon":5,"delta":1,"beta":"x","alpha":7}',
        WireReason.memberOrder,
      ),
      'a member of a later position first': (
        '{"beta":"x","alpha":7,"delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.memberOrder,
      ),
      'a repeated member': (
        '{"alpha":7,"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.duplicateKey,
      ),
      'a repeat after the last member': (
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g","alpha":7}',
        WireReason.duplicateKey,
      ),
      'a member the type does not declare': (
        '{"zeta":0,"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.unknownMember,
      ),
      'a member after the last': (
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g","zeta":0}',
        WireReason.unknownMember,
      ),
      'a name that differs in case': (
        '{"Alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.unknownMember,
      ),
      'a name that is a prefix of the expected one': (
        '{"alph":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.unknownMember,
      ),
      'a name that extends the expected one': (
        '{"alphas":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.unknownMember,
      ),
      'an escape that decodes to the expected name': (
        r'{"\u0061lpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.escapedName,
      ),
      'a canonical escape in a name': (r'{"a\nb":7}', WireReason.escapedName),
      'a solidus escape in a name': (r'{"al\/pha":7}', WireReason.escapedName),
      'a malformed escape in a name': (r'{"al\xpha":7}', WireReason.syntax),
      'a cut escape in a name': (r'{"al\u00', WireReason.underRead),
      'null at a member that is not nullable': (
        '{"alpha":null,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.nullNotAllowed,
      ),
      'a string at an int member': (
        '{"alpha":"7","beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.wrongType,
      ),
      'an array of values': ('[7,"x",1,5,"g"]', WireReason.wrongType),
      'a string': ('"alpha"', WireReason.wrongType),
      'null': ('null', WireReason.nullNotAllowed),
      'a trailing comma': (
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g",}',
        WireReason.syntax,
      ),
      'a name that is no string': ('{alpha:7}', WireReason.syntax),
      'a missing comma': (
        '{"alpha":7"beta":"x","delta":1,"epsilon":5,"gamma":"g"}',
        WireReason.syntax,
      ),
      'a missing colon': ('{"alpha"7', WireReason.syntax),
      'whitespace after the brace': ('{ "alpha":7}', WireReason.syntax),
      'a leading comma': (',{"alpha":7}', WireReason.syntax),
      'a text that ends in a value': (
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"',
        WireReason.underRead,
      ),
      'a text that ends in a name': ('{"alpha":7,"be', WireReason.underRead),
      'a text that ends after the name': ('{"alpha"', WireReason.underRead),
      'a text that ends after the brace': ('{', WireReason.underRead),
      'an empty text': ('', WireReason.underRead),
      'a byte after the object': (
        '{"alpha":7,"beta":"x","delta":1,"epsilon":5,"gamma":"g"}1',
        WireReason.syntax,
      ),
      'the first fault in the text: a wrong type before a cut': (
        '{"alpha":"x","beta"',
        WireReason.wrongType,
      ),
      'the first fault in the text: syntax before a wrong type': (
        '{"alpha":x,"beta":"y"}',
        WireReason.syntax,
      ),
      'the first fault in the text: an unknown name before a bad value': (
        '{"zeta":x}',
        WireReason.unknownMember,
      ),
    };
    for (final entry in refusals.entries) {
      test('refuses ${entry.key}', () {
        final (text, reason) = entry.value;
        expect(_refusal(text, readFlat5), reason, reason: text);
      });
    }

    test(
      'judges the depth at the brace, the 65th level before its contents',
      () {
        final inList = '[' * 63;
        final close = ']' * 63;
        const valid =
            '{"alpha":7,"beta":null,"delta":0,"epsilon":null,"gamma":"g"}';
        Object? readNested(JsonReader r) {
          for (var i = 0; i < 63; i++) {
            if (r.readArrayStart() != true) {
              return null;
            }
          }
          final value = readFlat5(r);
          for (var i = 0; i < 63 && value != null; i++) {
            if (r.readArrayNext() != false) {
              return null;
            }
          }
          return value;
        }

        expect(
          _read('$inList$valid$close', readNested).reason,
          WireReason.none,
        );
        expect(
          _refusal('[$inList$valid$close]', (r) {
            for (var i = 0; i < 64; i++) {
              if (r.readArrayStart() != true) {
                return null;
              }
            }
            return readFlat5(r);
          }),
          WireReason.depth,
        );
        // The 65th level is refused at its brace, whatever follows.
        expect(
          _refusal('${'[' * 64}{', (r) {
            for (var i = 0; i < 64; i++) {
              r.readArrayStart();
            }
            return readFlat5(r);
          }),
          WireReason.depth,
        );
      },
    );

    test(
      'a writer nested too deep refuses at the brace and writes nothing of it',
      () {
        final writer = JsonWriter();
        for (var i = 0; i < 64; i++) {
          expect(writer.writeArrayStart(), WireReason.none);
        }
        final length = writer.length;
        expect(writeFlat5(writer, _flat5), WireReason.depth);
        expect(writer.length, length);
      },
    );

    test('member names are only read or written inside an open object', () {
      final writer = JsonWriter();
      expect(() => writer.writeMemberName('alpha'), throwsStateError);
      final reader = JsonReader(_bytes('{}'));
      expect(() => reader.readMemberName(flat5Names, 0), throwsStateError);
      expect(() => reader.endObject(flat5Names), throwsStateError);
    });

    test('a member name with an unpaired surrogate is refused and nothing is written', () {
      final writer = JsonWriter()..writeObjectStart();
      expect(writer.writeMemberName('a\ud800'), WireReason.unpairedSurrogate);
      expect(writer.toText(), '{');
    });

    test('a type without members is an empty object', () {
      final reader = JsonReader(_bytes('{}'));
      expect(reader.beginObject(), isTrue);
      expect(reader.endObject(const []), isTrue);
      expect(reader.finish(), WireReason.none);
      final writer = JsonWriter();
      expect(writer.writeObjectStart(), WireReason.none);
      writer.writeObjectEnd();
      expect(writer.toText(), '{}');
      final refused = JsonReader(_bytes('{"a":1}'))..beginObject();
      expect(refused.endObject(const []), isFalse);
      expect(refused.reason, WireReason.unknownMember);
    });

    test('an object inside an object, a list and a nullable keeps its commas straight', () {
      // `{"o":{"alpha":1...},"p":[{...},{...}],"q":null}`, read with the primitives only.
      const flat =
          '{"alpha":1,"beta":null,"delta":0,"epsilon":null,"gamma":"a"}';
      const text = '{"o":$flat,"p":[$flat,$flat],"q":null}';
      const names = ['o', 'p', 'q'];
      final reader = JsonReader(_bytes(text));
      expect(reader.beginObject(), isTrue);
      expect(reader.readMemberName(names, 0), isTrue);
      expect(readFlat5(reader), isNotNull);
      expect(reader.readMemberName(names, 1), isTrue);
      var more = reader.readArrayStart();
      var count = 0;
      while (more == true) {
        expect(readFlat5(reader), isNotNull);
        count++;
        more = reader.readArrayNext();
      }
      expect(count, 2);
      expect(reader.readMemberName(names, 2), isTrue);
      expect(reader.consumeNull(), isTrue);
      expect(reader.endObject(names), isTrue);
      expect(reader.finish(), WireReason.none);
    });

    test('a refusal finishes the reader and keeps the first reason', () {
      final reader = JsonReader(_bytes('{"zeta":1}'));
      expect(readFlat5(reader), isNull);
      expect(reader.reason, WireReason.unknownMember);
      expect(reader.readInt32(), isNull);
      expect(reader.beginObject(), isFalse);
      expect(reader.readMemberName(flat5Names, 0), isFalse);
      expect(reader.reason, WireReason.unknownMember);
    });

    test('a twenty-member object round trips in order', () {
      final value = Wide20(
        [for (var i = 0; i < 10; i++) i * 1000003 - 5],
        [for (var i = 0; i < 10; i++) 'text $i "quoted"'],
      );
      final text = _write((w) => writeWide20(w, value));
      expect(text, startsWith('{"m00":-5,"m01":"text 0 \\"quoted\\"","m02":'));
      expect(text, endsWith('"m19":"text 9 \\"quoted\\""}'));
      expect(_read(text, readWide20).value, value);
    });
  });

  group('a union value', () {
    test('is written with \$type first, then the members of the case', () {
      expect(
        _write((w) => writeShape(w, const Circle('c', 5))),
        r'{"$type":"circle","label":"c","radius":5}',
      );
      expect(
        _write((w) => writeShape(w, const Circle(null, 1))),
        r'{"$type":"circle","label":null,"radius":1}',
      );
      expect(
        _write((w) => writeShape(w, const Square(3))),
        r'{"$type":"square","side":3}',
      );
    });

    test('reads back each case', () {
      for (final value in const [Circle('c', 5), Circle(null, 1), Square(3)]) {
        final text = _write((w) => writeShape(w, value));
        expect(_read(text, readShape).value, value, reason: text);
      }
    });

    final refusals = <String, (String, WireReason)>{
      r'$type not first': (r'{"side":3,"$type":"square"}', WireReason.unionTag),
      r'$type absent': (r'{"side":3}', WireReason.unionTag),
      'an empty object': ('{}', WireReason.unionTag),
      'a case the union does not declare': (
        r'{"$type":"triangle","side":3}',
        WireReason.unionTag,
      ),
      'a case id of another case': (
        r'{"$type":"Square","side":3}',
        WireReason.unionTag,
      ),
      r'a $type that is a number': (
        r'{"$type":1,"side":3}',
        WireReason.wrongType,
      ),
      r'a $type that is true': (
        r'{"$type":true,"side":3}',
        WireReason.wrongType,
      ),
      r'a $type that is an array': (
        r'{"$type":["square"],"side":3}',
        WireReason.wrongType,
      ),
      r'a $type that is an object': (
        r'{"$type":{},"side":3}',
        WireReason.wrongType,
      ),
      r'a $type that is null': (
        r'{"$type":null,"side":3}',
        WireReason.nullNotAllowed,
      ),
      r'a $type that is the empty string': (
        r'{"$type":"","side":3}',
        WireReason.unionTag,
      ),
      r'a $type with an escape': (
        r'{"\u0024type":"square","side":3}',
        WireReason.escapedName,
      ),
      'an array': (r'["square",3]', WireReason.wrongType),
      'null': ('null', WireReason.nullNotAllowed),
      'a case member missing': (
        r'{"$type":"square"}',
        WireReason.missingMember,
      ),
      'a case member unknown': (
        r'{"$type":"square","side":3,"extra":1}',
        WireReason.unknownMember,
      ),
      'a case member of another case': (
        r'{"$type":"square","radius":3}',
        WireReason.unknownMember,
      ),
      'a case member repeated': (
        r'{"$type":"square","side":3,"side":3}',
        WireReason.duplicateKey,
      ),
      'a case with its members out of order': (
        r'{"$type":"circle","radius":5,"label":"c"}',
        WireReason.memberOrder,
      ),
      'a tag with an escape in its value': (
        r'{"$type":"squar\u0065","side":3}',
        WireReason.nonCanonicalText,
      ),
      'a text that ends in the tag': (r'{"$type":"squ', WireReason.underRead),
      'a text that ends before the tag': ('{', WireReason.underRead),
    };
    for (final entry in refusals.entries) {
      test('refuses ${entry.key}', () {
        final (text, reason) = entry.value;
        expect(_refusal(text, readShape), reason, reason: text);
      });
    }

    test('counts one level, the case members do not add another', () {
      final writer = JsonWriter();
      for (var i = 0; i < 63; i++) {
        expect(writer.writeArrayStart(), WireReason.none);
      }
      expect(writeShape(writer, const Square(1)), WireReason.none);
      final deeper = JsonWriter();
      for (var i = 0; i < 64; i++) {
        expect(deeper.writeArrayStart(), WireReason.none);
      }
      final length = deeper.length;
      expect(writeShape(deeper, const Square(1)), WireReason.depth);
      expect(deeper.length, length);
    });

    test(
      'a case id with an unpaired surrogate is refused and nothing is written',
      () {
        final writer = JsonWriter();
        expect(writer.writeUnionStart('a\udc00'), WireReason.unpairedSurrogate);
        expect(writer.length, 0);
      },
    );
  });

  group('refuse', () {
    test('records a refusal found outside the reader and finishes it', () {
      final reader = JsonReader(_bytes('[1,2]'));
      expect(reader.readArrayStart(), isTrue);
      expect(reader.refuse(WireReason.undeclaredEnum), isNull);
      expect(reader.reason, WireReason.undeclaredEnum);
      expect(reader.readInt32(), isNull);
      expect(reader.refuse(WireReason.flagsMask), isNull);
      expect(reader.reason, WireReason.undeclaredEnum);
    });

    test('a refusal has a reason', () {
      expect(
        () => JsonReader(_bytes('1')).refuse(WireReason.none),
        throwsArgumentError,
      );
      expect(
        () => MessagePackReader(Uint8List(1)).refuse(WireReason.none),
        throwsArgumentError,
      );
    });

    test('MessagePackReader records a refusal too', () {
      final reader = MessagePackReader(Uint8List.fromList([0x03]));
      expect(reader.readInt32(), 3);
      expect(reader.refuse(WireReason.undeclaredEnum), isNull);
      expect(reader.reason, WireReason.undeclaredEnum);
      expect(reader.finish(), WireReason.undeclaredEnum);
    });
  });
}
