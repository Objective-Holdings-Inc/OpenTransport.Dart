// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Copies the spec files the vector runner needs into `test/generated/`, where a browser test can
/// fetch them from the test server (a browser cannot read the spec checkout from disk).
///
/// Run it from the package folder before a browser test:
///
/// ```text
/// dart run tool/embed_vectors.dart
/// dart test -p chrome --compiler dart2wasm test/vector_runner_test.dart
/// ```
///
/// The copies are byte for byte, are git-ignored and are never committed.
library;

import 'dart:io';

import 'spec_locator.dart';

/// The spec files the runner reads, relative to the spec checkout.
const List<String> specFiles = [
  'vectors/ieee.json',
  'vectors/decimal.json',
  'vectors/json-numbers.json',
  'vectors/decimal-arith.json',
  'vectors/wire.json',
  'vectors/objects.json',
  'conformance/catalog/objects.catalog.json',
  'vectors/generator-diagnostics.json',
  'vectors/manifest.json',
  'vectors/session.json',
  'spec/slots.json',
];

void main() {
  final spec = locateSpec(Directory.current);
  final target = Directory('test/generated/spec')..createSync(recursive: true);
  for (final relative in specFiles) {
    final source = File('${spec.path}/$relative');
    final name = relative.split('/').last;
    source.copySync('${target.path}/$name');
  }
  stdout.writeln(
    'embedded ${specFiles.length} spec files from ${spec.path} into ${target.path}',
  );
}
