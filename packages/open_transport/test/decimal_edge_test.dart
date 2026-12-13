// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The edge between `package:decimal` and the decimal128 slot (issues 33 and 77). The slot is a `Decimal128`, which
// holds the datum, exponent included (OT-WIRE-303); a `Decimal` holds a value only, so the conversion is exact for
// the value and is refused when no decimal128 datum has that value (OT-WIRE-307 `range`).
@TestOn('vm || wasm')
library;

import 'package:decimal/decimal.dart';
import 'package:open_transport/decimal.dart';
import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

void main() {
  _decimalText();

  void datum(String decimal, String text) {
    final value = Decimal.parse(decimal).toDecimal128();
    expect(value.toString(), text, reason: decimal);
    expect(value.toDecimal(), Decimal.parse(decimal), reason: decimal);
  }

  test('a Decimal becomes the datum of its plain text, exactly', () {
    datum('1.5', '1.5');
    datum('123.456', '123.456');
    datum('-0.25', '-0.25');
    datum('1000', '1000');
    datum('0', '0');
    datum('0.0000001', '1E-7');
    datum(
      '1234567890123456789012345678901234',
      '1234567890123456789012345678901234',
    );
  });

  test('an integer longer than 34 digits takes the smallest exponent that holds it', () {
    final value = Decimal.parse('1e40').toDecimal128();
    expect(value.coefficient, BigInt.from(10).pow(33));
    expect(value.exponent, 7);
    expect(value.toDecimal(), Decimal.parse('1e40'));
    final top = Decimal.parse('1e6144').toDecimal128();
    expect(top.exponent, 6111);
  });

  test(
    'a Decimal that no decimal128 holds is refused range, never rounded',
    () {
      for (final text in [
        '1234567890123456789012345678901234.5', // 35 significant digits
        '1e-6177', // below the smallest exponent
        '1e6145', // above the largest value
        '0.12345678901234567890123456789012345', // 35 digits after the point
      ]) {
        expect(
          () => Decimal.parse(text).toDecimal128(),
          throwsA(
            isA<WireException>().having(
              (e) => e.reason,
              'reason',
              WireReason.range,
            ),
          ),
          reason: text,
        );
      }
    },
  );

  test(
    'a huge exponent is refused range before any large integer is built',
    () {
      for (final text in ['1e1000000', '1e20000', '-1e7000', '1e6145']) {
        expect(
          () => Decimal.parse(text).toDecimal128(),
          throwsA(
            isA<WireException>().having(
              (e) => e.reason,
              'reason',
              WireReason.range,
            ),
          ),
          reason: text,
        );
      }
    },
    timeout: const Timeout(Duration(seconds: 2)),
  );

  test('the largest exponent still converts quickly', () {
    final top = Decimal.parse('1e6144').toDecimal128();
    expect(top.coefficient, BigInt.from(10).pow(33));
    expect(top.exponent, 6111);
  }, timeout: const Timeout(Duration(seconds: 2)));

  test('a Decimal carries no cohort: 1.50 and 1.5 are one Decimal, two Decimal128 data', () {
    final wide = Decimal128.parse('1.50');
    final narrow = Decimal128.parse('1.5');
    expect(wide.sameDatum(narrow), isFalse);
    expect(wide.toDecimal(), narrow.toDecimal());
    // The way back from a Decimal gives the cohort of its plain text, so a DTO keeps the Decimal128.
    expect(wide.toDecimal().toDecimal128().sameDatum(narrow), isTrue);
  });

  test('a zero of any exponent, and a negative zero, is the Decimal zero', () {
    expect(Decimal128.parse('0E-8').toDecimal(), Decimal.zero);
    expect(
      Decimal128.fromDatum(
        negative: true,
        coefficient: BigInt.zero,
        exponent: 3,
      ).toDecimal(),
      Decimal.zero,
    );
  });

  test('NaN and infinities have no Decimal: non-finite', () {
    for (final (hi, name) in [
      (0x7c00000000000000, 'NaN'),
      (0x7800000000000000, '+Infinity'),
      (0xf800000000000000, '-Infinity'),
    ]) {
      expect(
        Decimal128.fromBits(hi, 0).toDecimal,
        throwsA(
          isA<WireException>().having(
            (e) => e.reason,
            'reason',
            WireReason.nonFinite,
          ),
        ),
        reason: name,
      );
    }
  });
}

void _decimalText() {
  group('parseDecimalText: untrusted text to a datum, with no package:decimal object', () {
    test('the datum is the one toDecimal128 gives for the same value', () {
      for (final text in [
        '1.5',
        '1.50',
        '+123.456',
        '-0.25',
        '1000',
        '0',
        '-0.000',
        '0.0000001',
        '1e40',
        '1E+6144',
        '12.5e-3',
        '1e+005',
        '25E-0003',
        '7e0000000000000000000000001',
        '1234567890123456789012345678901234',
        '0.1234567890123456789012345678901234',
      ]) {
        final fromText = parseDecimalText(text);
        final fromDecimal = Decimal.parse(text).toDecimal128();
        expect(fromText.sameDatum(fromDecimal), isTrue, reason: text);
      }
    });

    test('a value no decimal128 holds is refused range, in milliseconds', () {
      for (final text in [
        '1e1000000000',
        '1e-1000000000',
        '-1e-100000000',
        '1e6145',
        '15e6144',
        '1e-6177',
        '1234567890123456789012345678901234.5',
        '1${'0' * 50}1',
      ]) {
        expect(
          () => parseDecimalText(text),
          throwsA(
            isA<WireException>().having(
              (e) => e.reason,
              'reason',
              WireReason.range,
            ),
          ),
          reason: text,
        );
      }
    }, timeout: const Timeout(Duration(seconds: 2)));

    test('long runs of digits are judged in linear time, without a StackOverflowError (round 4)', () {
      final zeros = '0' * 10000000;
      expect(parseDecimalText(zeros).toString(), '0');
      for (final text in [
        '1${'0' * 1000000}1',
        '0.${'0' * 10000000}1',
        '1.${'0' * 10000000}1e10000000',
        '7' * 10000000,
      ]) {
        expect(
          () => parseDecimalText(text),
          throwsA(
            isA<WireException>().having(
              (e) => e.reason,
              'reason',
              WireReason.range,
            ),
          ),
          reason: '${text.length} characters',
        );
      }
      expect(
        () => parseDecimalText('${'1' * 10000000}x'),
        throwsA(
          isA<WireException>().having(
            (e) => e.reason,
            'reason',
            WireReason.syntax,
          ),
        ),
      );
    }, timeout: const Timeout(Duration(seconds: 2)));

    test('text that is not a decimal literal is refused syntax', () {
      for (final text in [
        '',
        ' 1',
        '1 ',
        'abc',
        '1.2.3',
        '1e',
        'e5',
        '.',
        '-',
        '1e+',
        '0x10',
        'NaN',
        'Infinity',
        '١',
      ]) {
        expect(
          () => parseDecimalText(text),
          throwsA(
            isA<WireException>().having(
              (e) => e.reason,
              'reason',
              WireReason.syntax,
            ),
          ),
          reason: '"$text"',
        );
      }
    });
  });
}
