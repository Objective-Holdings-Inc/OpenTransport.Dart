// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// AGENTS.md rule 2: no dependency decodes or encodes the wire for us. `package:decimal` is a dependency for the
// conversion at the edge (lib/decimal.dart) and nothing else; `jsonDecode`, `msgpack_dart` and `pro_mpack` are on
// no path of this package. The scan reads every library file whole.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

const _forbidden = [
  'package:decimal',
  'msgpack_dart',
  'pro_mpack',
  'jsonDecode',
];

/// The one file that may name `package:decimal`.
const _decimalEdge = 'lib/decimal.dart';

void main() {
  test('no library file uses a wire codec of a dependency; package:decimal only at the edge', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(
      files.length,
      greaterThan(50),
      reason: 'the scan found too few files',
    );
    final problems = <String>[];
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      final text = file.readAsStringSync();
      for (final token in _forbidden) {
        if (token == 'package:decimal' && path == _decimalEdge) {
          continue;
        }
        if (text.contains(token)) {
          problems.add('$path names $token');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
    expect(
      File(_decimalEdge).readAsStringSync(),
      contains("import 'package:decimal/decimal.dart';"),
      reason: 'the edge is where package:decimal lives',
    );
  });
}
