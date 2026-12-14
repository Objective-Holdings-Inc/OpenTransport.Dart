// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Equality, hashing and ordering of the three decimal widths are by value, as in C#: every member of
// a cohort is equal and hashes alike, and `sameDatum` is the identity of the bits.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:math';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

Decimal64 _d64(String text) => Decimal128.parse(text).toDecimal64();

Decimal32 _d32(String text) => Decimal128.parse(text).toDecimal32();

void main() {
  test('a cohort is equal by value and hashes alike, in every width', () {
    for (final pair in const [
      ('1.50', '1.5'),
      ('1.5', '1.500'),
      ('100', '1E+2'),
      ('0.00', '0'),
      ('0E+3', '0E-8'),
      ('-2.50', '-2.5'),
    ]) {
      final a = Decimal128.parse(pair.$1);
      final b = Decimal128.parse(pair.$2);
      expect(a, b, reason: '${pair.$1} == ${pair.$2}');
      expect(a.hashCode, b.hashCode, reason: '${pair.$1} hash');
      expect(a.compareTo(b), 0);
      expect(_d64(pair.$1), _d64(pair.$2));
      expect(_d64(pair.$1).hashCode, _d64(pair.$2).hashCode);
      expect(_d32(pair.$1), _d32(pair.$2));
      expect(_d32(pair.$1).hashCode, _d32(pair.$2).hashCode);
    }
  });

  test('different values are not equal, and the sign counts', () {
    expect(Decimal128.parse('1.5'), isNot(Decimal128.parse('-1.5')));
    expect(Decimal128.parse('1.5'), isNot(Decimal128.parse('1.51')));
    expect(Decimal128.parse('15'), isNot(Decimal128.parse('1.5')));
    expect(_d64('1.5'), isNot(_d64('1.51')));
    expect(_d32('15'), isNot(_d32('1.5')));
    expect(Decimal128.parse('1.5'), isNot(const Decimal64.fromBits(0)));
  });

  test('sameDatum is the identity of the bits', () {
    final a = Decimal128.parse('1.50');
    expect(a.sameDatum(Decimal128.parse('1.50')), isTrue);
    expect(a.sameDatum(Decimal128.parse('1.5')), isFalse);
    expect(_d64('1.50').sameDatum(_d64('1.50')), isTrue);
    expect(_d64('1.50').sameDatum(_d64('1.5')), isFalse);
    expect(_d32('1.50').sameDatum(_d32('1.50')), isTrue);
    expect(_d32('1.50').sameDatum(_d32('1.5')), isFalse);
  });

  test('a negative zero equals zero by value and is another datum', () {
    final negative = Decimal128.fromDatum(
      negative: true,
      coefficient: BigInt.zero,
      exponent: -2,
    );
    expect(negative, Decimal128.zero);
    expect(negative.hashCode, Decimal128.zero.hashCode);
    expect(negative.sameDatum(Decimal128.zero), isFalse);
    final negative64 = Decimal64.fromDatum(
      negative: true,
      coefficient: BigInt.zero,
      exponent: 0,
    );
    expect(negative64, _d64('0'));
    expect(negative64.sameDatum(_d64('0')), isFalse);
  });

  test(
    'a pattern that holds no datum equals only the same bits and never throws',
    () {
      final nan = Decimal128.fromBits(0x7c00000000000000, 0);
      final infinity = Decimal128.fromBits(0x7800000000000000, 0);
      expect(nan, Decimal128.fromBits(0x7c00000000000000, 0));
      expect(nan.hashCode, Decimal128.fromBits(0x7c00000000000000, 0).hashCode);
      expect(nan, isNot(infinity));
      expect(nan, isNot(Decimal128.zero));
      expect(nan.sameDatum(nan), isTrue);
      expect(
        () => nan.compareTo(Decimal128.zero),
        throwsA(isA<WireException>()),
      );
      expect(Decimal32.fromBits(0x7c000000), Decimal32.fromBits(0x7c000000));
      expect(
        Decimal32.fromBits(0x7c000000),
        isNot(Decimal32.fromBits(0x78000000)),
      );
      expect(
        const Decimal64.fromBits(0x7c00000000000000),
        const Decimal64.fromBits(0x7c00000000000000),
      );
      // A coefficient of 10^7 in the small form of a decimal32 is no datum.
      expect(Decimal32.fromBits(0x3280_0000 | 0x989680 & 0x7fffff), isNotNull);
    },
  );

  test('decimal32 and decimal64 order by value', () {
    expect(_d64('1.50').compareTo(_d64('1.5')), 0);
    expect(_d64('1.4').compareTo(_d64('1.50')), lessThan(0));
    expect(_d64('-1.4').compareTo(_d64('-1.50')), greaterThan(0));
    expect(_d32('2').compareTo(_d32('1.9')), greaterThan(0));
    expect(
      () => Decimal32.fromBits(0x7c000000).compareTo(_d32('1')),
      throwsA(isA<WireException>()),
    );
  });

  test('values work as set members and map keys by value', () {
    final set = <Decimal128>{
      Decimal128.parse('1.50'),
      Decimal128.parse('1.5'),
      Decimal128.parse('2'),
    };
    expect(set, hasLength(2));
    final prices = {_d64('9.90'): 'a'};
    expect(prices[_d64('9.9')], 'a');
  });

  test('random data: equal by value exactly when compareTo is zero, and equal values hash alike', () {
    final random = Random(77);
    BigInt coefficient() =>
        BigInt.from(random.nextInt(60)) *
        BigInt.from(10).pow(random.nextInt(5));
    for (var i = 0; i < 20000; i++) {
      final a = Decimal128.fromDatum(
        negative: random.nextBool(),
        coefficient: coefficient(),
        exponent: random.nextInt(9) - 4,
      );
      final b = Decimal128.fromDatum(
        negative: random.nextBool(),
        coefficient: coefficient(),
        exponent: random.nextInt(9) - 4,
      );
      final equalByValue = a.compareTo(b) == 0;
      expect(a == b, equalByValue, reason: '$a == $b');
      if (equalByValue) {
        expect(a.hashCode, b.hashCode, reason: '$a hash $b');
      }
      expect(a.sameDatum(b), a.hi == b.hi && a.lo == b.lo);
    }
  });
}
