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
    final base = web.document.baseURI;
    final url = Uri.parse(base).resolve('generated/spec/$name').toString();
    final response = await web.window.fetch(url.toJS).toDart;
    if (!response.ok) {
      throw StateError(
        'could not fetch $url (status ${response.status}); run `dart run tool/embed_vectors.dart` first',
      );
    }
    return (await response.text().toDart).toDart;
  }
}
