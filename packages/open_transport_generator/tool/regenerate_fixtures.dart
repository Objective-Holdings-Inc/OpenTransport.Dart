/// Regenerates the committed generated fixtures `test/fixtures/out/objects`, `test/fixtures/out/rich`,
/// `test/fixtures/out/client_defaults` and `test/fixtures/out/duplex_hub` from the catalogs of the spec checkout (`OPENTRANSPORT_SPEC`, else the sibling
/// `OpenTransport`), the way a user runs the command: a config file and the CLI, with `build_runner`. `family`,
/// `frozen` and `desk` are generated from the catalogs and configs committed in `test/fixtures`.
///
/// ```text
/// dart run tool/regenerate_fixtures.dart
/// ```
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';

import '../../open_transport/tool/spec_locator.dart';

Future<void> main() async {
  final spec = locateSpec(Directory.current);
  final work = Directory('test/e2e_work/regenerate')
    ..createSync(recursive: true);
  try {
    for (final name in ['objects', 'rich', 'client-defaults', 'duplex-hub']) {
      final dir = name.replaceAll('-', '_');
      final config = File('${work.path}/$name.yaml')
        ..writeAsStringSync(
          'catalog: ${spec.absolute.path}/conformance/catalog/$name.catalog.json\n'
          'output: ${Directory.current.absolute.path}/test/fixtures/out/$dir\n'
          'library: $dir\n',
        );
      final code = await runGenerator(
        ['--config', config.path],
        out: stdout,
        err: stderr,
      );
      if (code != 0) {
        exitCode = code;
        return;
      }
    }
    for (final name in ['family', 'frozen', 'desk']) {
      final code = await runGenerator(
        ['--config', 'test/fixtures/$name.yaml'],
        out: stdout,
        err: stderr,
      );
      if (code != 0) {
        exitCode = code;
        return;
      }
    }
  } finally {
    work.deleteSync(recursive: true);
  }
}
