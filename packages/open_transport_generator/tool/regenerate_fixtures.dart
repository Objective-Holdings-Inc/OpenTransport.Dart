// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Regenerates the committed generated fixtures under `test/fixtures/out`: `objects`, `rich`,
/// `client_defaults`, `duplex_hub` and `session_scenarios` (the catalog of `conformance/scenarios`)
/// from the catalogs of the spec checkout (`OPENTRANSPORT_SPEC`, else the sibling `OpenTransport`),
/// the way a user runs the command: a config file and the CLI, with `build_runner`. `family`,
/// `frozen`, `desk` and `existing_types` (codecs and clients against the package `existing_contracts`, no
/// `build_runner`) are generated from the catalogs and configs committed in `test/fixtures`.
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
    // The record hub of the scenarios of `conformance/scenarios/record-hub.json` (issue 41).
    final scenarios = File('${work.path}/session-scenarios.yaml')
      ..writeAsStringSync(
        'catalog: ${spec.absolute.path}/conformance/scenarios/session.catalog.json\n'
        'output: ${Directory.current.absolute.path}/test/fixtures/out/session_scenarios\n'
        'library: session_scenarios\n',
      );
    final scenariosCode = await runGenerator(
      ['--config', scenarios.path],
      out: stdout,
      err: stderr,
    );
    if (scenariosCode != 0) {
      exitCode = scenariosCode;
      return;
    }
    for (final name in ['family', 'frozen', 'desk', 'existing_types']) {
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
