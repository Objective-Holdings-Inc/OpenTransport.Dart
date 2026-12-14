// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// dart2js is unsupported for 1.0 (design lock D4). Where the `int` is a double, the readers and writers of
/// `open_transport` throw instead of returning a wrong value (`ensureExactIntegers`). Generated code only calls
/// them, so every generated codec throws at its first use with the runtime's error. This file checks that guard in
/// Chrome: `dart test -p chrome test/generated_dart2js_refusal_test.dart`.
@TestOn('js')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'fixtures/out/objects/objects.dart';

void main() {
  test('a generated reader refuses to start, on both wires', () {
    expect(
      () => Flat5Codec.readJson(JsonReader(Uint8List(1))),
      throwsA(
        isA<UnsupportedError>().having(
          (e) => e.message,
          'message',
          contains('64-bit int'),
        ),
      ),
    );
    expect(
      () => Flat5Codec.readMessagePack(MessagePackReader(Uint8List(1))),
      throwsUnsupportedError,
    );
  });

  test('a generated writer refuses to start, on both wires', () {
    expect(
      () => Flat5Codec.writeJson(JsonWriter(), _flat5),
      throwsUnsupportedError,
    );
    expect(
      () => ShapeCodec.writeMessagePack(
        MessagePackWriter(),
        const Square(side: 1),
      ),
      throwsUnsupportedError,
    );
  });
}

final Flat5 _flat5 = Flat5(
  alpha: 1,
  beta: null,
  delta: Float16.fromBits(0x3c00),
  epsilon: null,
  gamma: 'g',
);
