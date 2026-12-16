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
      'message-values.json' => 'conformance/session',
      _ => 'vectors',
    };
    return File('${_root.path}/$folder/$name').readAsString();
  }
}
