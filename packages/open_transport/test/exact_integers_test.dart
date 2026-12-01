/// The VM and dart2wasm are the correctness targets (design lock D15); under dart2js the
/// readers refuse to start, which `dart2js_refusal_test.dart` proves.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

void main() {
  test('passes on the VM and on dart2wasm', () {
    expect(ensureExactIntegers, returnsNormally);
    // The facts the probe stands for: a 64-bit signed int with wrap-around.
    final twoPow53 = int.parse('9007199254740992');
    expect(twoPow53 + 1, int.parse('9007199254740993'));
    expect((twoPow53 + 1).toString(), '9007199254740993');
    final maxInt = int.parse('9223372036854775807');
    expect(maxInt + 1, lessThan(0));
    expect(maxInt + 1, int.parse('-9223372036854775808'));
  });

  test('every reader and writer checks it when it is created', () {
    // Nothing to refuse on this platform; the constructors must at least run the check without
    // throwing here, and the probe is the same function the constructors call.
    expect(MessagePackWriter.new, returnsNormally);
    expect(JsonWriter.new, returnsNormally);
    expect(JsonNumberReader.new, returnsNormally);
    expect(() => JsonReader(Uint8List(0)), returnsNormally);
    expect(() => WireUuid.fromBytes(Uint8List(16)), returnsNormally);
    expect(() => OffsetDateTime.fromEpochMicroseconds(0, 0), returnsNormally);
  });
}
