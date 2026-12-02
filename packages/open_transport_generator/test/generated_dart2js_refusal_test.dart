/// Under dart2js (a debug browser build) an `int` is a double, so the readers and writers of `open_transport` refuse to
/// start (design lock D15). Generated code only calls them, so every generated codec refuses at its first use with the
/// runtime's clear error, and a generated type has no way around it. This file runs only there:
/// `dart test -p chrome test/generated_dart2js_refusal_test.dart`.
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
