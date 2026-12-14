// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:io';

import '../../tool/spec_locator.dart';
import 'spec_source.dart';

/// Opens the spec checkout found by `locateSpec`, and fails with every path tried when there is none.
Future<SpecSource> openSpecSource() async =>
    _DirectorySpecSource(locateSpec(Directory.current));

final class _DirectorySpecSource implements SpecSource {
  _DirectorySpecSource(this._root);

  final Directory _root;

  @override
  String get description => _root.path;

  @override
  Future<String> read(String name) {
    final folder = switch (name) {
      'slots.json' => 'spec',
      'objects.catalog.json' => 'conformance/catalog',
      _ => 'vectors',
    };
    return File('${_root.path}/$folder/$name').readAsString();
  }
}
