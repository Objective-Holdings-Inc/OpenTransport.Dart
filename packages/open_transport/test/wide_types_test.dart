// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  test('Uint64 holds the whole range and orders by the unsigned value', () {
    expect(Uint64.maxValue.toString(), '18446744073709551615');
    expect(Uint64.maxValue.toBigInt(), (BigInt.one << 64) - BigInt.one);
    expect(Uint64.maxValue.bits, -1);
    expect(const Uint64.fromBits(1 << 63).toString(), '9223372036854775808');
    expect(
      const Uint64.fromBits(1 << 63).compareTo(Uint64.fromInt(5)),
      greaterThan(0),
    );
    expect(Uint64.fromInt(5).compareTo(Uint64.maxValue), lessThan(0));
    expect(Uint64.maxValue.compareTo(Uint64.maxValue), 0);
    expect(() => Uint64.maxValue.toInt(), throwsA(isA<WireException>()));
    expect(Uint64.fromInt(7).toInt(), 7);
    expect(() => Uint64.fromInt(-1), throwsA(isA<WireException>()));
    expect(
      () => Uint64.fromBigInt(BigInt.one << 64),
      throwsA(isA<WireException>()),
    );
    expect(Uint64.parse('18446744073709551615'), Uint64.maxValue);
    expect(
      () => Uint64.parse('18446744073709551616'),
      throwsA(isA<WireException>()),
    );
    expect(() => Uint64.parse('01'), throwsA(isA<WireException>()));
  });

  test('Int128 and Uint128 round trip BigInt over the whole range', () {
    final random = Random(51);
    BigInt randomBig(int bits) {
      var value = BigInt.zero;
      for (var i = 0; i < bits; i += 32) {
        value = (value << 32) | BigInt.from(random.nextInt(1 << 32));
      }
      return value & ((BigInt.one << bits) - BigInt.one);
    }

    final intMin = -(BigInt.one << 127);
    final intMax = (BigInt.one << 127) - BigInt.one;
    final uintMax = (BigInt.one << 128) - BigInt.one;
    for (final edge in [
      intMin,
      intMin + BigInt.one,
      -BigInt.one,
      BigInt.zero,
      BigInt.one,
      intMax,
    ]) {
      expect(Int128.fromBigInt(edge).toBigInt(), edge);
      expect(Int128.parse(edge.toString()).toBigInt(), edge);
    }
    for (final edge in [
      BigInt.zero,
      BigInt.one,
      intMax,
      intMax + BigInt.one,
      uintMax,
    ]) {
      expect(Uint128.fromBigInt(edge).toBigInt(), edge);
      expect(Uint128.parse(edge.toString()).toBigInt(), edge);
    }
    for (var i = 0; i < 2000; i++) {
      final signed = randomBig(128) - (BigInt.one << 127);
      expect(Int128.fromBigInt(signed).toBigInt(), signed);
      expect(Int128.fromBigInt(signed).toString(), signed.toString());
      final unsigned = randomBig(128);
      expect(Uint128.fromBigInt(unsigned).toBigInt(), unsigned);
    }
    expect(
      () => Int128.fromBigInt(intMax + BigInt.one),
      throwsA(isA<WireException>()),
    );
    expect(
      () => Int128.fromBigInt(intMin - BigInt.one),
      throwsA(isA<WireException>()),
    );
    expect(
      () => Uint128.fromBigInt(uintMax + BigInt.one),
      throwsA(isA<WireException>()),
    );
    expect(
      () => Uint128.fromBigInt(-BigInt.one),
      throwsA(isA<WireException>()),
    );
    expect(Int128.fromInt(-1).compareTo(Int128.fromInt(1)), lessThan(0));
    expect(Int128.fromInt(-1), const Int128.fromParts(-1, -1));
  });

  test('Int128.fromParts and Uint128.fromParts are const so a generated constructor default can name them', () {
    const zero = Int128.fromParts(0, 0);
    const wide = Int128.fromParts(1, 2);
    const unsigned = Uint128.fromParts(0, 3);
    const highBit = Uint64.fromBits(0x80000000 << 32 | 0x0);
    expect(zero.toBigInt(), BigInt.zero);
    expect(wide.toBigInt(), (BigInt.one << 64) + BigInt.two);
    expect(unsigned.toBigInt(), BigInt.from(3));
    expect(highBit.toString(), '9223372036854775808');
  });

  test(
    'the JSON text of the 128-bit kinds is the whole integer, never a double',
    () {
      final writer = JsonWriter()
        ..writeInt128(Int128.fromBigInt(-(BigInt.one << 127)))
        ..writeUint128(Uint128.fromBigInt((BigInt.one << 128) - BigInt.one));
      expect(
        writer.toText(),
        '-170141183460469231731687303715884105728340282366920938463463374607431768211455',
      );
      final reader = JsonNumberReader();
      expect(
        reader.parseInt128(_bytes('9007199254740993'))!.toBigInt(),
        BigInt.parse('9007199254740993'),
      );
      expect(reader.parseInt64(_bytes('9007199254740993')), 9007199254740993);
      expect(
        reader.parseInt64(_bytes('-9223372036854775808')),
        -9223372036854775807 - 1,
      );
      expect(reader.parseInt64(_bytes('9223372036854775808')), isNull);
      expect(reader.reason, WireReason.range);
      expect(
        reader.parseUint64(_bytes('18446744073709551615')),
        Uint64.maxValue,
      );
      expect(reader.parseUint128(_bytes('-1')), isNull);
      expect(reader.reason, WireReason.range);
    },
  );

  test('duration is an int64 count of microseconds on both wires', () {
    const duration = Duration(microseconds: 9007199254740993);
    final writer = MessagePackWriter()..writeDuration(duration);
    expect(MessagePackReader(writer.toBytes()).readDuration(), duration);
    final json = JsonWriter()..writeDuration(duration);
    expect(json.toText(), '9007199254740993');
    expect(JsonNumberReader().parseDuration(json.toBytes()), duration);
    expect(
      WireDuration.fromNanoseconds(BigInt.from(-2000)),
      const Duration(microseconds: -2),
    );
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
    expect(
      () => WireDuration.fromNanoseconds(BigInt.from(1000) << 70),
      throwsA(
        isA<WireException>().having(
          (e) => e.reason,
          'reason',
          WireReason.range,
        ),
      ),
    );
  });

  test('a JSON value is one number: whitespace, a second value and a BOM are syntax', () {
    final reader = JsonNumberReader();
    for (final text in [
      ' 1',
      '1 ',
      '1\n',
      '1,2',
      '1 2',
      '\u0000',
      '+1',
      '01',
      '1.',
      '.5',
      '--1',
    ]) {
      expect(reader.parseInt32(_bytes(text)), isNull, reason: text);
      expect(reader.reason, isNot(WireReason.none), reason: text);
    }
    expect(
      reader.parseInt32(Uint8List.fromList([0xef, 0xbb, 0xbf, 0x31])),
      isNull,
    );
    expect(reader.reason, WireReason.syntax);
    expect(reader.parseInt32(Uint8List(0)), isNull);
    expect(reader.reason, WireReason.underRead);
    expect(reader.parseInt32(_bytes('"1"')), isNull);
    expect(reader.reason, WireReason.wrongType);
    expect(reader.parseInt32(_bytes('null')), isNull);
    expect(reader.reason, WireReason.nullNotAllowed);
    expect(reader.parseInt32(_bytes('true')), isNull);
    expect(reader.reason, WireReason.wrongType);
    expect(reader.parseInt32(_bytes('NaN')), isNull);
    expect(reader.reason, WireReason.syntax);
    expect(reader.parseBinary64(_bytes('Infinity')), isNull);
    expect(reader.reason, WireReason.syntax);
  });
}
