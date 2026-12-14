// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'spec_source.dart';

/// Opens the embedded copies of the spec files that `tool/embed_vectors.dart` wrote into
/// `test/generated/spec`, fetched from the test server.
Future<SpecSource> openSpecSource() async => _FetchedSpecSource();

final class _FetchedSpecSource implements SpecSource {
  @override
  String get description =>
      'test/generated/spec (embedded by tool/embed_vectors.dart)';

  @override
  Future<String> read(String name) async {
    final url = _embedUrl(name);
    final response = await web.window.fetch(url.toJS).toDart;
    if (!response.ok) {
      throw StateError(
        'could not fetch $url (status ${response.status}); run `dart run tool/embed_vectors.dart` first',
      );
    }
    return (await response.text().toDart).toDart;
  }
}

/// `tool/embed_vectors.dart` writes under `test/generated/spec`. dart test serves the package, so a
/// file in `test/session/` must not resolve `generated/spec` relative to that folder.
String _embedUrl(String name) {
  final base = Uri.parse(web.document.baseURI);
  const marker = '/test/';
  final index = base.path.indexOf(marker);
  if (index < 0) {
    return base.resolve('generated/spec/$name').toString();
  }
  return base
      .replace(
        path:
            '${base.path.substring(0, index + marker.length)}generated/spec/$name',
      )
      .toString();
}
