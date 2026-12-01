/// The VM and dart2wasm are the correctness targets (design lock D15); under dart2js the
/// readers refuse to start, which `dart2js_refusal_test.dart` proves.
@TestOn('vm || wasm')
library;

import 'dart:convert';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/spec_source_loader.dart';

void main() {
  test(
    'WireReason is none and the 28 reason codes of the slot table, in order',
    () async {
      final source = await openSpecSource();
      final slots =
          jsonDecode(await source.read('slots.json')) as Map<String, Object?>;
      final codes = [
        for (final reason in slots['reasons']! as List<Object?>)
          (reason! as Map<String, Object?>)['code']! as String,
      ];
      expect(codes, hasLength(28));
      expect(WireReason.values.map((r) => r.code).toList(), ['none', ...codes]);
    },
  );

  test('the codes are unique', () {
    final codes = WireReason.values.map((r) => r.code).toSet();
    expect(codes, hasLength(WireReason.values.length));
  });
}
