// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The shared conformance vectors (design lock D2, D4): every case of every vector file is run
// against the codecs, on the Dart VM and on dart2wasm. A case this package cannot run is counted as
// out-of-scope (or marked pending-owner by the file) and printed, never passed.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';

import 'package:test/test.dart';

import 'support/catalog.dart';
import 'support/spec_source.dart';
import 'support/spec_source_loader.dart';
import 'support/vector_file.dart';
import 'support/vector_runner.dart';

/// The files whose every case must run and pass: the numeric files, `wire.json`, and `objects.json`
/// (enums, flags, objects, generics, unions, `json` trees and nullables on both wires, design lock D19).
const List<String> _vectorFiles = [
  'ieee.json',
  'decimal.json',
  'json-numbers.json',
  'decimal-arith.json',
  'wire.json',
  'objects.json',
];

/// The out-of-scope cases a numeric file may hold, with the reason that makes them so.
///
/// `decimal-arith.json`: the fixed96 conversions, the C# `System.Decimal` shape, which has no Dart type: 12
/// before spec e01caee, which adds three more for the second C# type of a decimal128 slot (P81). The test
/// below still requires every out-of-scope reason to be a fixed96 one.
const Map<String, int> _declaredOutOfScope = {'decimal-arith.json': 15};

void main() {
  late SpecSource source;
  final reports = <String, FileReport>{};

  setUpAll(() async {
    source = await openSpecSource();
    final catalog = Catalog.parse(await source.read('objects.catalog.json'));
    for (final name in _vectorFiles) {
      final file = await VectorFile.load(source, name);
      reports[name] = runVectorFile(file, catalog: catalog);
    }
    print('spec files: ${source.description}');
    for (final report in reports.values) {
      print(report.summary());
    }
  });

  for (final name in _vectorFiles) {
    test('$name: every case passes and none is skipped', () {
      final report = reports[name]!;
      final declared = _declaredOutOfScope[name] ?? 0;
      expect(report.failures, isEmpty, reason: report.failures.join('\n'));
      expect(
        report.outOfScope,
        declared,
        reason: '$name has out-of-scope cases it did not declare',
      );
      expect(
        report.outOfScopeReasons.keys.every((r) => r.startsWith('fixed96')),
        isTrue,
        reason: '${report.outOfScopeReasons}',
      );
      expect(report.pending, 0, reason: '$name has pending-owner cases');
      expect(
        report.passed,
        report.total - declared,
        reason: '$name has cases that did not pass',
      );
      expect(report.total, greaterThan(0));
    });
  }

  test('a case that throws is a failed case with its id, and the group goes on', () async {
    // The first case has no `items`, so building its value throws a null check error.
    final broken = await VectorFile.load(
      _InMemorySource(
        '{"cases": ['
        '{"id": "list.golden.no-items", "kind": "list", "slot": "list<int32>", '
        '"expect": "golden", "value": {}, "msgpack": "90", "json": "[]"},'
        '{"id": "list.golden.empty", "kind": "list", "slot": "list<int32>", '
        '"expect": "golden", "value": {"items": []}, "msgpack": "90", "json": "[]"}'
        ']}',
      ),
      'broken.json',
    );
    final report = runVectorFile(broken);
    expect(report.total, 2);
    expect(report.passed, 1);
    expect(report.failures, hasLength(1));
    expect(report.failures.single, startsWith('list.golden.no-items: '));
    expect(report.failures.single, contains('unexpected'));
  });

  test(
    'every case the manifest plans is in the file and was counted',
    () async {
      final manifest = jsonDecode(
        await source.read('manifest.json'),
      ) as Map<String, Object?>;
      for (final entry in manifest['files']! as List<Object?>) {
        final file = entry! as Map<String, Object?>;
        final name = file['file']! as String;
        final report = reports[name];
        if (report == null) {
          continue;
        }
        var planned = 0;
        for (final kind in file['planned']! as List<Object?>) {
          final counts = kind! as Map<String, Object?>;
          planned +=
              (counts['golden']! as int) +
              (counts['refuse']! as int) +
              (counts['write']! as int);
        }
        expect(
          report.total,
          planned,
          reason: '$name: cases run against cases the manifest plans',
        );
      }
    },
  );

  // 295 at spec 5d4fdcb (work package V1: 109 flags cases, three new fixture types); 192 at spec
  // 2d81d3a. The manifest test above derives the count; this one pins that nothing is skipped.
  test('objects.json: all 295 cases pass on both wires', () {
    final report = reports['objects.json']!;
    expect(report.failures, isEmpty, reason: report.failures.join('\n'));
    expect(report.total, 295);
    expect(report.passed, 295);
    expect(report.pending, 0);
    expect(report.outOfScope, 0);
  });
}

/// A spec source that holds one file's text, for the tests of the runner itself.
final class _InMemorySource implements SpecSource {
  _InMemorySource(this._text);

  final String _text;

  @override
  String get description => 'memory';

  @override
  Future<String> read(String name) async => _text;
}
