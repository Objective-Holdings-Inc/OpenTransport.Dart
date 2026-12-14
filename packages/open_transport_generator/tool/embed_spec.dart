// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Copies the spec files the browser run of the generated vector test needs into `test/generated/spec`, where the
/// test server can serve them (a browser cannot read the spec checkout from disk).
///
/// ```text
/// dart run tool/embed_spec.dart
/// dart test -p chrome --compiler dart2wasm test/generated_objects_vectors_test.dart
/// ```
///
/// The copies are byte for byte, are git-ignored and are never committed.
library;

import 'dart:io';

import '../../open_transport/tool/spec_locator.dart';

/// The spec files the generated tests read, relative to the spec checkout.
const List<String> specFiles = [
  'vectors/objects.json',
  'conformance/catalog/objects.catalog.json',
];

void main() {
  final spec = locateSpec(Directory.current);
  final target = Directory('test/generated/spec')..createSync(recursive: true);
  for (final relative in specFiles) {
    File('${spec.path}/$relative')
        .copySync('${target.path}/${relative.split('/').last}');
  }
  stdout.writeln(
    'embedded ${specFiles.length} spec files from ${spec.path} into ${target.path}',
  );
}
