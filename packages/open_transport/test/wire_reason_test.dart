// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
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
