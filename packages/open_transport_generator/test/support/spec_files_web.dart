// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// The text of the spec file [name], fetched from the test server: `tool/embed_spec.dart` copied it into
/// `test/generated/spec`.
Future<String> readSpecFile(String name) async {
  final base = web.document.baseURI;
  final url = Uri.parse(base).resolve('generated/spec/$name').toString();
  final response = await web.window.fetch(url.toJS).toDart;
  if (!response.ok) {
    throw StateError(
      'could not fetch $url (status ${response.status}); run `dart run tool/embed_spec.dart` first',
    );
  }
  return (await response.text().toDart).toDart;
}
