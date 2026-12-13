// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// dart2js is unsupported for 1.0 (design lock D4). Its `int` is a double and cannot hold the 64-bit
/// and wider kinds, so every entry point throws a clear error instead of returning a wrong value
/// (`ensureExactIntegers`). This file checks that guard in Chrome:
/// `dart test -p chrome test/dart2js_refusal_test.dart`.
@TestOn('js')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

void main() {
  test('ensureExactIntegers refuses to start with a clear error', () {
    expect(
      ensureExactIntegers,
      throwsA(
        isA<UnsupportedError>().having(
          (e) => e.message,
          'message',
          contains('64-bit int'),
        ),
      ),
    );
  });

  test('every reader and writer refuses to start', () {
    expect(MessagePackWriter.new, throwsUnsupportedError);
    expect(JsonWriter.new, throwsUnsupportedError);
    expect(JsonNumberReader.new, throwsUnsupportedError);
    expect(() => MessagePackReader(Uint8List(1)), throwsUnsupportedError);
    expect(() => JsonReader(Uint8List(1)), throwsUnsupportedError);
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(0, 0),
      throwsUnsupportedError,
    );
    expect(() => Decimal128.fromBits(0, 0), throwsUnsupportedError);
  });

  test('the 128-bit factories and toBigInt refuse to start; the const fromParts cannot (issue 29)', () {
    expect(() => Int128.fromBigInt(BigInt.one), throwsUnsupportedError);
    expect(() => Int128.fromInt(1), throwsUnsupportedError);
    expect(() => Int128.parse('1'), throwsUnsupportedError);
    expect(
      () => const Int128.fromParts(0, 1).toBigInt(),
      throwsUnsupportedError,
    );
    expect(() => Uint128.fromBigInt(BigInt.one), throwsUnsupportedError);
    expect(() => Uint128.fromInt(1), throwsUnsupportedError);
    expect(() => Uint128.parse('1'), throwsUnsupportedError);
    expect(
      () => const Uint128.fromParts(0, 1).toBigInt(),
      throwsUnsupportedError,
    );
  });
}
