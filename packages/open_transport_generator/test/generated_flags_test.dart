// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generated flags type is a complete immutable bit-set value type: named constants, the set operators, queries,
// and strict codecs. No value has an undeclared bit; the decoder refuses what is not declared (no silent mask), and the
// writer refuses a cast value (`4 as Rights`, S5-Q9). `Rights` is generated with `none` and `all`; `Permission` and
// `Mask64` of the rich catalog declare some of them themselves.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'fixtures/out/frozen/frozen.dart';
import 'fixtures/out/rich/rich.dart' as rich;

Uint8List text(String s) => Uint8List.fromList(s.codeUnits);

/// The reason that reading [input] as JSON ends with, and whether a value came back.
(Rights?, WireReason) readJson(String input) {
  final reader = JsonReader(text(input));
  final value = RightsCodec.readJson(reader);
  return (value, reader.reason);
}

(Rights?, WireReason) readPack(List<int> bytes) {
  final reader = MessagePackReader(Uint8List.fromList(bytes));
  final value = RightsCodec.readMessagePack(reader);
  return (value, reader.reason);
}

void main() {
  const view = Rights.view;
  const update = Rights.update;
  const remove = Rights.remove;

  group('the constants', () {
    test('none is zero, all is the declared bits, and bits is the integer', () {
      expect(Rights.none.bits, 0);
      expect(Rights.all.bits, 11);
      expect([view.bits, update.bits, remove.bits], [1, 2, 8]);
      expect(Rights.none.isEmpty, isTrue);
      expect(Rights.none.isNotEmpty, isFalse);
      expect(view.isEmpty, isFalse);
      expect(view.isNotEmpty, isTrue);
      expect(Rights.all, view | update | remove);
    });

    test('a catalog that declares none or all keeps its own', () {
      expect(rich.Permission.none.bits, 0);
      expect(rich.Permission.all.bits, 7);
      expect(rich.Mask64.all.bits, -1, reason: 'all 64 bits, as an int');
      expect(rich.Mask64.none.bits, 0);
    });
  });

  group('fromBits, the one way to build a value from an integer', () {
    test(
      'every combination of the declared bits is built, and bits reads it back',
      () {
        // The declared bits are 1, 2 and 8: eight combinations.
        for (final bits in [0, 1, 2, 3, 8, 9, 10, 11]) {
          expect(Rights.fromBits(bits).bits, bits);
        }
        expect(Rights.fromBits(0), Rights.none);
        expect(Rights.fromBits(11), Rights.all);
        expect(Rights.fromBits(3), view | update);
        expect(Rights.fromBits(view.bits), view);
      },
    );

    test('an undeclared bit throws a WireException with flags-mask, and no bit is dropped silently', () {
      for (final bad in [4, 5, 12, 16, 255, 256, -1, -9223372036854775808]) {
        expect(
          () => Rights.fromBits(bad),
          throwsA(
            isA<WireException>().having(
              (e) => e.reason,
              'reason',
              WireReason.flagsMask,
            ),
          ),
          reason: '$bad',
        );
      }
    });

    test(
      'a 64-bit mask: bit 63 and bit 0 are built, the pattern is the int',
      () {
        expect(rich.Mask64.fromBits(-1), rich.Mask64.all);
        expect(rich.Mask64.fromBits(1), rich.Mask64.low);
        expect(rich.Mask64.fromBits(-9223372036854775808), rich.Mask64.high);
        expect(
          rich.Mask64.fromBits(-9223372036854775807),
          rich.Mask64.low | rich.Mask64.high,
        );
      },
    );

    test('a mask with a gap (11 has no bit 4) refuses the bit in the gap and nothing else', () {
      expect(() => Rights.fromBits(4), throwsA(isA<WireException>()));
      expect(Rights.fromBits(8 | 1), view | remove);
      expect(rich.Permission.fromBits(0), rich.Permission.none);
      expect(rich.Permission.fromBits(7), rich.Permission.all);
      expect(() => rich.Permission.fromBits(8), throwsA(isA<WireException>()));
    });

    test('the reader and fromBits agree on every integer of the kind: the same integers pass and fail', () {
      for (var bits = -2; bits <= 300; bits++) {
        final read = readJson('$bits');
        if (bits < 0 || bits > 255) {
          expect(read.$1, isNull, reason: '$bits');
          continue;
        }
        if (read.$1 == null) {
          expect(read.$2, WireReason.flagsMask, reason: '$bits');
          expect(() => Rights.fromBits(bits), throwsA(isA<WireException>()));
        } else {
          expect(Rights.fromBits(bits), read.$1, reason: '$bits');
        }
      }
    });
  });

  group('the operators stay inside the declared mask', () {
    test('| & ^', () {
      expect((view | update).bits, 3);
      expect((view | update) & update, update);
      expect((view | update) & remove, Rights.none);
      expect((view | update) ^ update, view);
      expect(view ^ view, Rights.none);
      expect((view ^ remove).bits, 9);
    });

    test(
      '~ is the complement within the declared bits: bit 4 is never set',
      () {
        expect(~view, update | remove);
        expect((~view).bits, 10);
        expect(~Rights.all, Rights.none);
        expect(~Rights.none, Rights.all);
        expect(~~view, view);
        for (final value in [
          Rights.none,
          view,
          update,
          remove,
          view | update,
          view | remove,
          update | remove,
          Rights.all,
        ]) {
          expect((~value).bits & ~Rights.all.bits, 0);
          expect(value | ~value, Rights.all);
          expect(value & ~value, Rights.none);
          expect({(value ^ Rights.all).bits, (~value).bits}, hasLength(1));
        }
      },
    );

    test('- and without take bits away and never add one', () {
      expect(Rights.all - update, view | remove);
      expect(Rights.all.without(update), view | remove);
      expect(view - update, view);
      expect(view - view, Rights.none);
      expect(Rights.none - Rights.all, Rights.none);
    });

    test('the 64-bit mask: the complement of a high bit stays in 64 bits', () {
      // The declared mask is all 64 bits (Mask64 declares `all`), so the complement of bit 0 is -2 as an int.
      expect((~rich.Mask64.low).bits, -2);
      expect(~rich.Mask64.low | rich.Mask64.low, rich.Mask64.all);
      expect(~rich.Mask64.high & rich.Mask64.high, rich.Mask64.none);
      expect(~rich.Mask64.all, rich.Mask64.none);
      expect((rich.Mask64.low | rich.Mask64.high).bits, -9223372036854775807);
      expect(
        (rich.Mask64.low | rich.Mask64.high) - rich.Mask64.low,
        rich.Mask64.high,
      );
      expect((rich.Mask64.all - rich.Mask64.low).bits, -2);
    });
  });

  group('queries', () {
    test('contains needs every bit of the other, containsAny one', () {
      final both = view | update;
      expect(both.contains(view), isTrue);
      expect(both.contains(both), isTrue);
      expect(both.contains(Rights.none), isTrue);
      expect(both.contains(view | remove), isFalse);
      expect(both.contains(remove), isFalse);
      expect(both.containsAny(view | remove), isTrue);
      expect(both.containsAny(remove), isFalse);
      expect(both.containsAny(Rights.none), isFalse);
    });

    test(
      'values lists the set members in declaration order, and is unmodifiable',
      () {
        expect((update | view).values, [view, update]);
        expect(Rights.none.values, isEmpty);
        expect(Rights.all.values, [view, update, remove]);
        expect(() => Rights.all.values.add(view), throwsUnsupportedError);
        // A declared member of value 0 is never listed.
        expect(rich.Permission.read.values, [rich.Permission.read]);
        expect(rich.Permission.none.values, isEmpty);
      },
    );

    test('describe lists the names; toString cannot be overridden on an extension type', () {
      expect((view | update).describe(), 'Rights(view|update)');
      expect(Rights.none.describe(), 'Rights(none)');
      expect(Rights.all.describe(), 'Rights(view|update|remove)');
      expect(
        (rich.Permission.read | rich.Permission.write).describe(),
        'Permission(read|write)',
      );
    });

    test('equality and the hash code are by bits', () {
      expect(view | update, update | view);
      expect((view | update).hashCode, (update | view).hashCode);
      expect(view == update, isFalse);
      expect({view | update, update | view}, hasLength(1));
    });
  });

  group('the wire', () {
    final both = view | update;

    test('a combined value is the integer 3 on both wires and reads back', () {
      final json = JsonWriter();
      expect(RightsCodec.writeJson(json, both), WireReason.none);
      expect(json.toText(), '3');
      final pack = MessagePackWriter();
      expect(RightsCodec.writeMessagePack(pack, both), WireReason.none);
      expect(pack.toBytes(), [3]);
      expect(readJson('3'), (both, WireReason.none));
      expect(readPack([3]), (both, WireReason.none));
      for (final value in [
        Rights.none,
        view,
        remove,
        Rights.all,
        view | remove,
      ]) {
        final w = JsonWriter();
        expect(RightsCodec.writeJson(w, value), WireReason.none);
        expect(readJson(w.toText()).$1, value);
        final m = MessagePackWriter();
        expect(RightsCodec.writeMessagePack(m, value), WireReason.none);
        expect(readPack(m.toBytes()).$1, value);
      }
    });

    test('the decoder refuses an undeclared bit, with no silent mask', () {
      for (final input in ['4', '5', '12', '15', '16', '255']) {
        final (value, reason) = readJson(input);
        expect(value, isNull, reason: input);
        expect(reason, WireReason.flagsMask, reason: input);
      }
      expect(readPack([4]), (null, WireReason.flagsMask));
      expect(readPack([0x10]), (null, WireReason.flagsMask));
      expect(readPack([0xcc, 0xff]), (null, WireReason.flagsMask));
    });

    test('the decoder refuses a negative value, a fraction, an integral double, a string, a boolean and null', () {
      expect(readJson('-1').$1, isNull);
      expect(readJson('-1').$2, isNot(WireReason.none));
      expect(readPack([0xff]).$1, isNull);
      expect(readPack([0xff]).$2, isNot(WireReason.none));
      expect(readJson('1.5').$1, isNull);
      expect(readJson('1.5').$2, isNot(WireReason.none));
      expect(readJson('3.0').$1, isNull);
      expect(readJson('"3"').$1, isNull);
      expect(readJson('true').$1, isNull);
      expect(readJson('null').$1, isNull);
      expect(readJson('256'), (null, WireReason.range));
      expect(readPack([0xa1, 0x33]).$1, isNull);
      expect(readPack([0xc0]).$1, isNull);
    });

    test(
      'the writer refuses a value cast from an integer with an undeclared bit',
      () {
        for (final bad in [4 as Rights, 12 as Rights, 255 as Rights]) {
          expect(
            RightsCodec.writeJson(JsonWriter(), bad),
            WireReason.flagsMask,
          );
          expect(
            RightsCodec.writeMessagePack(MessagePackWriter(), bad),
            WireReason.flagsMask,
          );
        }
      },
    );
  });
}
