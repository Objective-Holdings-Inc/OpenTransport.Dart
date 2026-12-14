// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The JSON reader of the test code that reads the spec's catalog files (`test/support/lossless_json.dart`): an integer
// is exact whatever its size, and the grammar is the strict one.
@TestOn('vm || wasm')
library;

import 'package:test/test.dart';

import 'support/lossless_json.dart';

void main() {
  test('an integer beyond 2^63 keeps every bit', () {
    expect(
      parseLosslessJson('[18446744073709551615, -9223372036854775808, 0, -0]'),
      [
        BigInt.parse('18446744073709551615'),
        BigInt.parse('-9223372036854775808'),
        BigInt.zero,
        BigInt.zero,
      ],
    );
  });

  test('a number with a fraction or an exponent is a double', () {
    expect(parseLosslessJson('[1.5, 2e3, -0.25E-1]'), [1.5, 2000.0, -0.025]);
  });

  test('objects, arrays, strings and literals', () {
    expect(
      parseLosslessJson(
        '{"a": [true, false, null], "b": {"c": "x\\n\\u00e9\\"\\\\\\/"}, "d": {}, "e": []}',
      ),
      {
        'a': [true, false, null],
        'b': {'c': 'x\né"\\/'},
        'd': <String, Object?>{},
        'e': <Object?>[],
      },
    );
  });

  test('a surrogate pair written as two escapes is the one character', () {
    expect(parseLosslessJson(r'"\ud83d\ude00"'), '\u{1F600}');
  });

  test('what it writes it reads back, with every bit of an integer', () {
    final tree = <String, Object?>{
      'all': BigInt.parse('18446744073709551615'),
      'list': [true, null, 1.5, 'x\n"y'],
      'empty': <String, Object?>{},
    };
    expect(parseLosslessJson(encodeLosslessJson(tree)), tree);
    expect(
      encodeLosslessJson(tree),
      '{"all":18446744073709551615,"list":[true,null,1.5,"x\\n\\"y"],"empty":{}}',
    );
  });

  test('it refuses a number that has no JSON text', () {
    expect(() => encodeLosslessJson(double.nan), throwsArgumentError);
    expect(() => encodeLosslessJson(double.infinity), throwsArgumentError);
  });

  for (final refused in [
    '',
    '[1,]',
    '{"a":1,}',
    '{"a":1 "b":2}',
    '{"a":1,"a":2}',
    '01',
    '1.',
    '1e',
    '+1',
    '.5',
    '[1] 2',
    '"unterminated',
    '"a\u0001b"',
    r'"\x"',
    r'"\u12"',
    r'"\u+041"',
    r'"\u-041"',
    r'"\u 041"',
    '-',
    '-01',
    '[',
    '{"a"}',
    'nul',
    'tru',
    '{1:2}',
  ]) {
    test('refuses ${refused.replaceAll('\u0001', r'\u0001')}', () {
      expect(() => parseLosslessJson(refused), throwsFormatException);
    });
  }
}
