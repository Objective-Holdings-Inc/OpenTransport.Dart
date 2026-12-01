/// Under dart2js (a debug browser build) an `int` is a double and cannot hold the 64-bit and wider
/// kinds, so every entry point refuses to start with a clear error (design lock D15). This file runs
/// only there: `dart test -p chrome test/dart2js_refusal_test.dart`.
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
    expect(() => WireUuid.fromBytes(Uint8List(16)), throwsUnsupportedError);
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(0, 0),
      throwsUnsupportedError,
    );
    expect(() => Decimal128.fromBits(0, 0), throwsUnsupportedError);
  });
}
