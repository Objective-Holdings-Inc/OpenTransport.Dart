// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// `CatalogCheck` (tools/CatalogCheck of the spec repository) is the conformance validator of the catalog format; the
// generator is not a second one. This test runs it on every catalog the generator tests generate from. It builds the
// tool from a `git archive` of the spec checkout into the worktree's git-ignored `.scratch` folder (never inside the
// spec checkout) and fails, never skips, when `dotnet`, `git` or the tool is missing.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/mini_catalog.dart';
import 'support/spec_files_io.dart';

/// The scratch folder of the worktree (the package is two folders below the worktree root).
final Directory scratch = Directory('../../.scratch/spec-tools');

Future<String> run(
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  final result = await Process.run(
    executable,
    args,
    workingDirectory: workingDirectory,
  );
  expect(
    result.exitCode,
    0,
    reason: '$executable ${args.join(' ')}\n${result.stdout}\n${result.stderr}',
  );
  return result.stdout as String;
}

/// Builds `CatalogCheck` from the committed sources of the spec checkout, once per spec commit.
Future<String> catalogCheck() async {
  final spec = specRoot().path;
  final head = (await run('git', ['-C', spec, 'rev-parse', 'HEAD'])).trim();
  final stamp = File('${scratch.path}/stamp');
  final dll = File('${scratch.path}/out/CatalogCheck.dll');
  if (!dll.existsSync() ||
      !stamp.existsSync() ||
      stamp.readAsStringSync() != head) {
    if (scratch.existsSync()) {
      scratch.deleteSync(recursive: true);
    }
    scratch.createSync(recursive: true);
    final archive = '${scratch.path}/spec.tar';
    // The paths are what `tools/CatalogCheck` builds from: its project, its one ProjectReference
    // (`src/OpenTransport.Validation`), the build props, the central package versions
    // (`Directory.Packages.props`: the projects name packages without a version) and the SDK pin, and the
    // files it reads. A new ProjectReference of the tool, or another root file it imports, must be added here
    // (issue 54). `git archive` needs a real git checkout
    // of the spec: a folder that is itself an archive fails with git's `rev-parse` error (issue 60).
    await run('git', [
      '-C',
      spec,
      'archive',
      '-o',
      File(archive).absolute.path,
      'HEAD',
      'tools/CatalogCheck',
      'src/OpenTransport.Validation',
      'src/Directory.Build.props',
      'spec',
      'conformance/catalog',
      'Directory.Build.props',
      'Directory.Packages.props',
      'global.json',
      'VERSION',
    ]);
    await run('tar', ['-xf', 'spec.tar'], workingDirectory: scratch.path);
    await run('dotnet', [
      'build',
      'tools/CatalogCheck',
      '-c',
      'Release',
      '-o',
      'out',
      '-v',
      'q',
    ], workingDirectory: scratch.path);
    stamp.writeAsStringSync(head);
  }
  return dll.absolute.path;
}

void main() {
  late String tool;

  setUpAll(() async => tool = await catalogCheck());

  Future<ProcessResult> check(String path) => Process.run('dotnet', [
    tool,
    'file',
    path,
    '--schema',
    File('${scratch.path}/spec/catalog.schema.json').absolute.path,
  ]);

  test(
    'the spec fixtures and the committed copies are valid catalogs',
    () async {
      final family = await check('test/fixtures/catalogs/family.catalog.json');
      expect(family.exitCode, 0, reason: '${family.stdout}${family.stderr}');
      final desk = await check('test/fixtures/catalogs/desk.catalog.json');
      expect(desk.exitCode, 0, reason: '${desk.stdout}${desk.stderr}');
      final existing = await check(
        'test/fixtures/catalogs/existing_types.catalog.json',
      );
      expect(
        existing.exitCode,
        0,
        reason: '${existing.stdout}${existing.stderr}',
      );
      final work = Directory('test/e2e_work/catalog_check_spec')
        ..createSync(recursive: true);
      addTearDown(() => work.deleteSync(recursive: true));
      for (final name in [
        'minimal',
        'objects',
        'rich',
        'client-defaults',
        'duplex-hub',
        'anonymous',
      ]) {
        final file = File('${work.path}/$name.catalog.json')
          ..writeAsStringSync(await readSpecFile('$name.catalog.json'));
        final r = await check(file.path);
        expect(r.exitCode, 0, reason: '$name: ${r.stdout}${r.stderr}');
      }
    },
  );

  test(
    'the catalog of the unit tests, the golden files and the CLI test is valid',
    () async {
      final file = File('test/e2e_work/catalog_check_mini/mini.catalog.json')
        ..parent.createSync(recursive: true);
      addTearDown(() => file.parent.deleteSync(recursive: true));
      file.writeAsStringSync(miniCatalog);
      final r = await check(file.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    },
  );

  test('the tool does refuse: a catalog with an unknown key fails with the code and the pointer', () async {
    final file = File(
      'test/e2e_work/catalog_check_refused/refused.catalog.json',
    )..parent.createSync(recursive: true);
    addTearDown(() => file.parent.deleteSync(recursive: true));
    file.writeAsStringSync(
      jsonEncode({
        ...jsonDecode(miniCatalog) as Map<String, Object?>,
        'serializers': <Object?>[],
      }),
    );
    final r = await check(file.path);
    expect(r.exitCode, isNot(0));
    expect(
      '${r.stdout}${r.stderr}',
      allOf(contains('schema'), contains('/serializers')),
    );
  });
}
