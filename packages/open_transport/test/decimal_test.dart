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
import 'package:open_transport/src/serialization/decimal_format.dart';
import 'package:test/test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

BigInt _random(Random random, int digits) {
  var value = BigInt.zero;
  for (var i = 0; i < digits; i++) {
    value = value * BigInt.from(10) + BigInt.from(random.nextInt(10));
  }
  return value;
}

void main() {
  test('the integer validators agree with the big-integer decoder on random and edge patterns', () {
    final random = Random(41);
    final edges = [
      0,
      1,
      0x7fffffff,
      0x80000000,
      0xffffffff,
      0x7c000000,
      0x7e000000,
      0xfc000000,
      0x78000000,
    ];
    for (var i = 0; i < 200000; i++) {
      final bits = i < edges.length ? edges[i] : random.nextInt(1 << 32);
      expect(
        validateDecimal32(bits),
        DecimalFormat.decimal32.decode(BigInt.from(bits)).reason,
        reason: bits.toRadixString(16),
      );
    }
    for (var i = 0; i < 200000; i++) {
      final bits = (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32);
      final shifted = i.isEven
          ? bits
          : bits & ~(0x1f << 58) | ((24 + random.nextInt(8)) << 58);
      expect(
        validateDecimal64(shifted),
        DecimalFormat.decimal64
            .decode(BigInt.from(shifted).toUnsigned(64))
            .reason,
        reason: shifted.toRadixString(16),
      );
    }
    for (var i = 0; i < 200000; i++) {
      final hi = (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32);
      final lo = (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32);
      // Keep the sign and the combination field mostly in the finite range so the limit is hit.
      final shaped = i.isEven
          ? hi
          : (hi & ~(0x1f << 58)) | (random.nextInt(24) << 58);
      final wide =
          (BigInt.from(shaped).toUnsigned(64) << 64) |
          BigInt.from(lo).toUnsigned(64);
      expect(
        validateDecimal128(shaped, lo),
        DecimalFormat.decimal128.decode(wide).reason,
        reason: wide.toRadixString(16),
      );
    }
  });

  test('every width: datum, bits, text and back, over random data', () {
    final random = Random(42);
    final reader = JsonNumberReader();
    for (var i = 0; i < 4000; i++) {
      final negativeSign = random.nextBool();
      final c32 = _random(random, 1 + random.nextInt(7));
      final x32 = Decimal32.fromDatum(
        negative: negativeSign && c32 != BigInt.zero,
        coefficient: c32,
        exponent: random.nextInt(192) - 101,
      );
      final c64 = _random(random, 1 + random.nextInt(16));
      final x64 = Decimal64.fromDatum(
        negative: negativeSign && c64 != BigInt.zero,
        coefficient: c64,
        exponent: random.nextInt(768) - 398,
      );
      final c128 = _random(random, 1 + random.nextInt(34));
      final x128 = Decimal128.fromDatum(
        negative: negativeSign && c128 != BigInt.zero,
        coefficient: c128,
        exponent: random.nextInt(12288) - 6176,
      );
      expect(x32.coefficient, c32);
      expect(x64.coefficient, c64);
      expect(x128.coefficient, c128);
      expect(
        reader.parseDecimal32(_bytes(x32.toString())),
        x32,
        reason: x32.toString(),
      );
      expect(
        reader.parseDecimal64(_bytes(x64.toString())),
        x64,
        reason: x64.toString(),
      );
      expect(
        reader.parseDecimal128(_bytes(x128.toString())),
        x128,
        reason: x128.toString(),
      );
      expect(Decimal32.fromBits(x32.bits), x32);
      expect(Decimal128.fromBits(x128.hi, x128.lo).coefficient, c128);
    }
  });

  test('the worked examples of number-text.md section 4.4', () {
    String text(bool negative, String c, int q) => Decimal128.fromDatum(
      negative: negative,
      coefficient: BigInt.parse(c),
      exponent: q,
    ).toString();
    expect(text(false, '0', 0), '0');
    expect(text(false, '0', -2), '0.00');
    expect(text(false, '0', -8), '0E-8');
    expect(text(false, '0', 3), '0E+3');
    expect(text(false, '150', -2), '1.50');
    expect(text(false, '1', 3), '1E+3');
    expect(text(false, '1000', 0), '1000');
    expect(text(false, '10', 2), '1.0E+3');
    expect(text(true, '1230', -2), '-12.30');
    expect(text(false, '1', -6), '0.000001');
    expect(text(false, '1', -7), '1E-7');
    expect(text(true, '1234', -10), '-1.234E-7');
    expect(
      text(false, '9999999999999999999999999999999999', 6111),
      '9.999999999999999999999999999999999E+6144',
    );
    expect(text(false, '1', -6176), '1E-6176');
    expect(
      text(false, '1500000000000000000000000000000000', 6111),
      '1.500000000000000000000000000000000E+6144',
    );
  });

  test('cohorts are distinct data of equal value', () {
    final a = Decimal128.parse('1.50');
    final b = Decimal128.parse('1.5');
    expect(a, b);
    expect(a.sameDatum(b), isFalse);
    expect(a.compareTo(b), 0);
    expect(a.coefficient, BigInt.from(150));
    expect(a.exponent, -2);
    expect(b.exponent, -1);
    final writer = MessagePackWriter()
      ..writeDecimal128(a)
      ..writeDecimal128(b);
    final reader = MessagePackReader(writer.toBytes());
    expect(reader.readDecimal128()!.sameDatum(a), isTrue);
    expect(reader.readDecimal128()!.sameDatum(b), isTrue);
  });

  test('the all-zero bit pattern is the datum 0E-6176, not the value zero with exponent 0', () {
    final zeroBits = Decimal128.fromBits(0, 0);
    expect(zeroBits.exponent, -6176);
    expect(zeroBits, Decimal128.zero);
    expect(zeroBits.sameDatum(Decimal128.zero), isFalse);
    expect(Decimal128.zero.toString(), '0');
    expect(zeroBits.toString(), '0E-6176');
  });

  test('exact conversions between widths keep the datum and refuse what does not fit', () {
    final value = Decimal128.parse('1.50');
    expect(value.toDecimal64().toDecimal128(), value);
    expect(value.toDecimal32().toDecimal128(), value);
    expect(
      () => Decimal128.parse('12345678').toDecimal32(),
      throwsA(isA<WireException>()),
    );
    expect(
      () => Decimal128.parse('1E+100').toDecimal32(),
      throwsA(isA<WireException>()),
    );
    expect(Decimal128.parse('1E+100').toDecimal64().exponent, 100);
    expect(Decimal128.fromInt(-42).toBigInt(), BigInt.from(-42));
    expect(Decimal128.parse('1E+3').toBigInt(), BigInt.from(1000));
    expect(Decimal128.parse('1.50').toString(), '1.50');
    expect(
      () => Decimal128.parse('1.5').toBigInt(),
      throwsA(isA<WireException>()),
    );
    expect(Decimal128.parse('1.0').toBigInt(), BigInt.one);
    expect(
      () => Decimal128.fromBigInt(BigInt.from(10).pow(34)),
      throwsA(isA<WireException>()),
    );
    expect(
      Decimal128.fromBigInt(BigInt.from(10).pow(34) - BigInt.one).toString(),
      '9999999999999999999999999999999999',
    );
    expect(
      Decimal128.fromUint64(Uint64.maxValue).toString(),
      '18446744073709551615',
    );
    expect(
      Decimal128.fromInt128(Int128.fromBigInt(-(BigInt.one << 100))).toBigInt(),
      -(BigInt.one << 100),
    );
    expect(
      () => Decimal128.fromInt128(Int128.fromBigInt(-(BigInt.one << 126))),
      throwsA(isA<WireException>()),
    );
  });

  test('exact arithmetic agrees with big integers and keeps the IEEE preferred exponent', () {
    final random = Random(43);
    for (var i = 0; i < 3000; i++) {
      final ca = _random(random, 1 + random.nextInt(12));
      final cb = _random(random, 1 + random.nextInt(12));
      final qa = random.nextInt(21) - 10;
      final qb = random.nextInt(21) - 10;
      final na = random.nextBool();
      final nb = random.nextBool();
      final a = Decimal128.fromDatum(
        negative: na,
        coefficient: ca,
        exponent: qa,
      );
      final b = Decimal128.fromDatum(
        negative: nb,
        coefficient: cb,
        exponent: qb,
      );
      final sa = na ? -ca : ca;
      final sb = nb ? -cb : cb;
      final q = min(qa, qb);
      BigInt scaled(BigInt v, int e) => v * BigInt.from(10).pow(e - q);
      final sum = a.addExact(b);
      expect(sum.exponent, q, reason: '$a + $b');
      expect(
        scaled(sa, qa) + scaled(sb, qb),
        sum.isNegative ? -sum.coefficient : sum.coefficient,
        reason: '$a + $b',
      );
      final difference = a.subtractExact(b);
      expect(
        scaled(sa, qa) - scaled(sb, qb),
        difference.isNegative
            ? -difference.coefficient
            : difference.coefficient,
      );
      final product = a.multiplyExact(b);
      expect(product.exponent, qa + qb);
      expect(
        sa * sb,
        product.isNegative ? -product.coefficient : product.coefficient,
      );
      expect(a.compareTo(b), scaled(sa, qa).compareTo(scaled(sb, qb)).sign);
      expect(sum.subtractExact(b).compareTo(a), 0);
      expect(
        sum.isNegative && sum.coefficient == BigInt.zero,
        isFalse,
        reason: 'zero is positive',
      );
    }
  });

  test('divide rounds the exact quotient once, with every mode', () {
    final x = Decimal128.parse('0.6999999999999999999999999999999999');
    final two = Decimal128.parse('2');
    final tenth = Decimal128.parse('0.1');
    // The exact quotient is 0.34999999999999999999999999999999995: one rounding gives 0.3, two would give 0.4.
    expect(x.divide(two, tenth, DecimalRounding.toEven).toString(), '0.3');
    expect(
      Decimal128.parse('10')
          .divide(
            Decimal128.parse('4'),
            Decimal128.parse('0.01'),
            DecimalRounding.toEven,
          )
          .toString(),
      '2.50',
    );
    expect(
      Decimal128.parse('1')
          .divide(
            Decimal128.parse('3'),
            Decimal128.parse('0.01'),
            DecimalRounding.toPositiveInfinity,
          )
          .toString(),
      '0.34',
    );
    expect(
      Decimal128.parse('-1')
          .divide(
            Decimal128.parse('3'),
            Decimal128.parse('0.01'),
            DecimalRounding.toNegativeInfinity,
          )
          .toString(),
      '-0.34',
    );
    expect(
      Decimal128.parse('-1')
          .divide(
            Decimal128.parse('3'),
            Decimal128.parse('0.01'),
            DecimalRounding.toZero,
          )
          .toString(),
      '-0.33',
    );
    expect(
      Decimal128.parse('0.5')
          .divide(
            Decimal128.parse('1'),
            Decimal128.parse('1'),
            DecimalRounding.toEven,
          )
          .toString(),
      '0',
    );
    expect(
      Decimal128.parse('1.5')
          .divide(
            Decimal128.parse('1'),
            Decimal128.parse('1'),
            DecimalRounding.toEven,
          )
          .toString(),
      '2',
    );
    expect(
      Decimal128.parse('2.5')
          .divide(
            Decimal128.parse('1'),
            Decimal128.parse('1'),
            DecimalRounding.awayFromZero,
          )
          .toString(),
      '3',
    );
    expect(
      Decimal128.parse('-0.4')
          .divide(
            Decimal128.parse('1'),
            Decimal128.parse('1'),
            DecimalRounding.toEven,
          )
          .toString(),
      '0',
      reason: 'a rounded negative zero is zero',
    );
    expect(
      () =>
          Decimal128.parse('1')
              .divide(Decimal128.zero, tenth, DecimalRounding.toEven),
      throwsA(
        isA<WireException>().having(
          (e) => e.reason,
          'reason',
          WireReason.nonFinite,
        ),
      ),
    );
  });

  test('quantize extends with zeros, round never extends', () {
    expect(
      Decimal128.parse('1.5')
          .quantize(Decimal128.parse('0.0001'), DecimalRounding.toEven)
          .toString(),
      '1.5000',
    );
    expect(
      Decimal128.parse('1.5').round(4, DecimalRounding.toEven).toString(),
      '1.5',
    );
    expect(
      Decimal128.parse('12345').round(-2, DecimalRounding.toEven).toString(),
      '1.23E+4',
    );
    expect(
      Decimal128.parse('1.005').round(2, DecimalRounding.toEven).toString(),
      '1.00',
    );
    expect(
      Decimal128.parse('1.015').round(2, DecimalRounding.toEven).toString(),
      '1.02',
    );
    expect(
      Decimal128.parse('2.5').round(0, DecimalRounding.toEven).toString(),
      '2',
    );
    expect(
      Decimal128.parse('2.5').round(0, DecimalRounding.awayFromZero).toString(),
      '3',
    );
  });

  test('range and non-finite refusals of the arithmetic', () {
    final max = Decimal128.parse('9.999999999999999999999999999999999E+6144');
    WireReason reasonOf(void Function() body) {
      try {
        body();
      } on WireException catch (e) {
        return e.reason;
      }
      return WireReason.none;
    }

    expect(reasonOf(() => max.addExact(max)), WireReason.nonFinite);
    expect(
      reasonOf(() => max.multiplyExact(Decimal128.parse('10'))),
      WireReason.nonFinite,
    );
    expect(
      reasonOf(
        () => Decimal128.parse('1E+33').addExact(Decimal128.parse('0.5')),
      ),
      WireReason.range,
    );
    expect(
      reasonOf(
        () =>
            Decimal128.parse('9999999999999999999999999999999999')
                .multiplyExact(Decimal128.parse('9')),
      ),
      WireReason.range,
    );
    expect(
      Decimal128.parse('1E+6111')
          .multiplyExact(Decimal128.parse('1'))
          .toString(),
      '1E+6111',
    );
    expect(
      Decimal128.parse('1.000000000000000000000000000000000E+6144')
          .addExact(Decimal128.zero)
          .toString(),
      '1.000000000000000000000000000000000E+6144',
      reason: 'IEEE clamping adds zeros to reach the top exponent',
    );
  });

  test('NaN and infinity patterns are refused and print by name', () {
    expect(Decimal128.fromBits(0x7c00000000000000, 0).toString(), 'NaN');
    expect(Decimal128.fromBits(0x7800000000000000, 0).toString(), 'Infinity');
    expect(Decimal128.fromBits(0xf800000000000000, 0).toString(), '-Infinity');
    expect(Decimal128.fromBits(0x7c00000000000000, 0).isFinite, isFalse);
    expect(
      () => Decimal128.fromBits(0x7c00000000000000, 0).coefficient,
      throwsA(isA<WireException>()),
    );
    expect(Decimal32.fromBits(0x7c000000).toString(), 'NaN');
    expect(Decimal32.fromBits(0x78000000).toString(), 'Infinity');
    expect(const Decimal64.fromBits(0x7c00000000000000).toString(), 'NaN');
    expect(
      const Decimal64.fromBits(0xf800000000000000).toString(),
      '-Infinity',
    );
    final writer = MessagePackWriter();
    expect(
      writer.writeDecimal128(Decimal128.fromBits(0x7c00000000000000, 0)),
      WireReason.nonFinite,
    );
    expect(
      writer.writeDecimal32(Decimal32.fromBits(0x6cb89680)),
      WireReason.range,
    );
    expect(writer.length, 0);
  });
}
