// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:io';

import '../../../open_transport/tool/spec_locator.dart';

/// The text of the spec file [name] (a base name such as `rich.catalog.json` or `objects.json`), read from the
/// spec checkout found by `locateSpec` (`OPENTRANSPORT_SPEC`, else the sibling checkout). A missing spec or file
/// fails with every path tried; it is never a skip.
Future<String> readSpecFile(String name) async {
  final root = locateSpec(Directory.current);
  for (final folder in const ['conformance/catalog', 'vectors', 'spec']) {
    final file = File('${root.path}/$folder/$name');
    if (file.existsSync()) {
      return file.readAsString();
    }
  }
  throw StateError('the spec file $name is not in ${root.path}');
}

/// The spec checkout folder (VM only), for tests that run the spec's own tools.
Directory specRoot() => locateSpec(Directory.current);
