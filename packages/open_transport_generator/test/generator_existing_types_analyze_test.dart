// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The analyzer is the check of the mode `types_library` (issue 56): the generated codecs and clients name every type,
// member, constructor argument, enum value and union case of the catalog, so a library that does not match fails
// `dart analyze`. Each library below is `existing_contracts` with one mismatch (`lib/broken/`); the control analyses
// the same generated code against the matching library and is clean.
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/spec_files_io.dart';

const String good = 'package:existing_contracts/existing_contracts.dart';

/// Generates [catalogText] (the catalog of the fixture by default) against [typesLibrary] into a folder of the package
/// (so its analysis options and package configuration apply), analyses it with the rules of the repository, and returns
/// the result.
Future<ProcessResult> analyse(
  String typesLibrary,
  String name, {
  String? catalogText,
  bool looseCasts = false,
}) async {
  final dir = Directory('test/e2e_work/existing_analyze/$name')
    ..createSync(recursive: true);
  addTearDown(() {
    if (dir.parent.existsSync()) {
      dir.parent.deleteSync(recursive: true);
    }
  });
  final files = generateCatalog(
    readCatalog(
      catalogText ??
          File('test/fixtures/catalogs/existing_types.catalog.json')
              .readAsStringSync(),
    ),
    library: 'existing_types',
    typesLibrary: typesLibrary,
  );
  for (final e in files.entries) {
    File('${dir.path}/${e.key}').writeAsStringSync(e.value);
  }
  if (looseCasts) {
    // The rules of the repository, but for `strict-casts`: what an application that does not set it sees.
    File('${dir.path}/analysis_options.yaml').writeAsStringSync(
      'include: ../../../../../../analysis_options.yaml\n'
      'analyzer:\n  language:\n    strict-casts: false\n',
    );
  }
  return Process.run(Platform.resolvedExecutable, [
    'analyze',
    '--fatal-infos',
    dir.path,
  ]);
}

void main() {
  test(
    'control: the matching library and the generated files analyse clean',
    () async {
      final r = await analyse(good, 'good');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // The library of the mismatch, the generated file that must carry the diagnostic, and the diagnostics (the names of
  // the analyzer rules): each is a compile error in that file, not a runtime failure. The file is named because a broken
  // library redefines one class and the rest of the package still names the original, which draws noise elsewhere.
  const mismatches = {
    'a type of the catalog that the library lacks': (
      'missing_type',
      'account_state.dart',
      ['undefined_shown_name', 'undefined_class'],
    ),
    'a member of the catalog that the class lacks': (
      'missing_member',
      'account_summary.dart',
      ['undefined_getter', 'undefined_named_parameter'],
    ),
    'a member with another type than the catalog gives it': (
      'wrong_member_type',
      'account_summary.dart',
      ['argument_type_not_assignable'],
    ),
    'a nullable member where the catalog says it is not': (
      'nullable_member',
      'account_summary.dart',
      ['argument_type_not_assignable'],
    ),
    'a member of a wider type': (
      'wider_member_type',
      'account_summary.dart',
      ['argument_type_not_assignable'],
    ),
    'a member of no type (dynamic) under strict-casts': (
      'dynamic_member',
      'account_summary.dart',
      ['argument_type_not_assignable'],
    ),
    'a constructor parameter the catalog does not list, required': (
      'extra_required_parameter',
      'account_summary.dart',
      ['missing_required_argument'],
    ),
    'an enum that lacks a value the catalog lists': (
      'missing_enum_value',
      'connector_kind.dart',
      ['undefined_enum_constant'],
    ),
    'a union that is not sealed': (
      'unsealed_union',
      'account_stream_message.dart',
      ['non_exhaustive_switch_expression'],
    ),
    'an enum with a value the catalog does not list': (
      'extra_enum_value',
      'connector_kind.dart',
      ['non_exhaustive_switch_expression'],
    ),
    'a flags class without the entry fromBits(int)': (
      'flags_without_from_bits',
      'account_rights.dart',
      ['undefined_method'],
    ),
    'a flags class without the getter bits': (
      'flags_without_bits',
      'account_rights.dart',
      ['undefined_getter'],
    ),
    'a flags class whose fromBits takes text, not the integer': (
      'flags_from_bits_of_text',
      'account_rights.dart',
      ['argument_type_not_assignable'],
    ),
    'a union case that is not a subtype of the union': (
      'case_not_a_subtype',
      'account_stream_message.dart',
      ['non_exhaustive_switch_expression'],
    ),
  };

  for (final MapEntry(key: what, value: (library, file, rules))
      in mismatches.entries) {
    test('$what fails dart analyze', () async {
      final r = await analyse(
        'package:existing_contracts/broken/$library.dart',
        library,
      );
      final output = '${r.stdout}${r.stderr}';
      expect(r.exitCode, isNot(0), reason: output);
      for (final rule in rules) {
        expect(
          output,
          contains(RegExp('${RegExp.escape(file)}:\\d+:\\d+ - .* - $rule')),
          reason: output,
        );
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('a member of no type (dynamic) passes without strict-casts: the one wider type that does', () async {
    final r = await analyse(
      'package:existing_contracts/broken/dynamic_member.dart',
      'dynamic_member_loose',
      looseCasts: true,
    );
    final output = '${r.stdout}${r.stderr}';
    expect(
      output,
      isNot(contains(RegExp(r'account_summary\.dart:\d+'))),
      reason: output,
    );
    final wider = await analyse(
      'package:existing_contracts/broken/wider_member_type.dart',
      'wider_member_type_loose',
      looseCasts: true,
    );
    expect(
      '${wider.stdout}${wider.stderr}',
      contains(
        RegExp(
          r'account_summary\.dart:\d+:\d+ - .* - argument_type_not_assignable',
        ),
      ),
      reason: 'an Object member is refused with strict-casts off too',
    );
  }, timeout: const Timeout(Duration(minutes: 4)));

  // The classes the generator writes itself are a library that already exists as well: the codecs and clients written
  // against the committed output of the default mode (the types of that output, by a relative import) analyse clean, flags
  // types included (each has the entry `fromBits` and the getter `bits`), so the names, constructors and members of both
  // modes agree.
  final spec = specRoot().path;
  final againstGenerated = {
    'desk': (
      File('test/fixtures/catalogs/desk.catalog.json').readAsStringSync(),
      'desk',
    ),
    'family': (
      File('test/fixtures/catalogs/family.catalog.json').readAsStringSync(),
      'family',
    ),
    'frozen': (
      File('test/fixtures/catalogs/frozen.catalog.json').readAsStringSync(),
      'frozen',
    ),
    'rich': (
      File('$spec/conformance/catalog/rich.catalog.json').readAsStringSync(),
      'rich',
    ),
    'client_defaults': (
      File('$spec/conformance/catalog/client-defaults.catalog.json')
          .readAsStringSync(),
      'client_defaults',
    ),
    'session_scenarios': (
      File('$spec/conformance/scenarios/session.catalog.json')
          .readAsStringSync(),
      'session_scenarios',
    ),
  };
  for (final MapEntry(key: name, value: (text, folder))
      in againstGenerated.entries) {
    test(
      'the codecs and clients of $name analyse clean against the types the default mode wrote',
      () async {
        final r = await analyse(
          '../../../fixtures/out/$folder/$folder.dart',
          'generated_$name',
          catalogText: text,
        );
        // The relative import of this test sits before the `package:` imports, so the lint `directives_ordering` reports
        // those after it; a configured `types_library` is a package URI and is sorted among them. That
        // report, on exactly such an import line, is the only one allowed: anything else fails.
        final output = '${r.stdout}${r.stderr}';
        final issue = RegExp(r'^\s*(info|warning|error) - (\S+?):(\d+):\d+ - ');
        final unexpected = <String>[];
        for (final line in output.split('\n')) {
          final match = issue.firstMatch(line);
          if (match == null) {
            continue;
          }
          if (line.endsWith('directives_ordering')) {
            final lines = File(
              'test/e2e_work/existing_analyze/generated_$name/${match[2]}',
            ).readAsLinesSync();
            final flagged = int.parse(match[3]!) - 1;
            final relative = lines.indexWhere(
              (l) => l.startsWith("import '../../../fixtures/out/"),
            );
            if (lines[flagged].startsWith("import 'package:") &&
                relative != -1 &&
                relative < flagged) {
              continue;
            }
          }
          unexpected.add(line);
        }
        expect(unexpected, isEmpty, reason: output);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
