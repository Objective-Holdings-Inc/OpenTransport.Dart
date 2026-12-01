// The shared conformance vectors (design lock D2, D15): every case of every numeric vector file is
// run against the codecs, on the Dart VM and on dart2wasm. A case this package cannot run is
// counted as out-of-scope or pending-owner and printed, never passed.
/// The VM and dart2wasm are the correctness targets (design lock D15); under dart2js the
/// readers refuse to start, which `dart2js_refusal_test.dart` proves.
@TestOn('vm || wasm')
library;

import 'dart:convert';

import 'package:test/test.dart';

import 'support/catalog.dart';
import 'support/spec_source.dart';
import 'support/spec_source_loader.dart';
import 'support/vector_file.dart';
import 'support/vector_runner.dart';

/// The files whose every case must run and pass.
const List<String> _numericFiles = [
  'ieee.json',
  'decimal.json',
  'json-numbers.json',
  'decimal-arith.json',
  'wire.json',
];

/// The out-of-scope cases a numeric file may hold, with the reason that makes them so.
const Map<String, int> _declaredOutOfScope = {'decimal-arith.json': 12};

/// The file of objects, unions, enums and `json` trees: its JSON side runs against the fixture catalog;
/// its MessagePack object layout is pending the owner (P15).
const String _objectsFile = 'objects.json';

void main() {
  late SpecSource source;
  final reports = <String, FileReport>{};

  setUpAll(() async {
    source = await openSpecSource();
    final catalog = Catalog.parse(
      await source.read('fixture.opentransport.json'),
    );
    for (final name in [..._numericFiles, _objectsFile]) {
      final file = await VectorFile.load(source, name);
      reports[name] = runVectorFile(file, catalog: catalog);
    }
    print('spec files: ${source.description}');
    for (final report in reports.values) {
      print(report.summary());
    }
  });

  for (final name in _numericFiles) {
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

  test(
    '$_objectsFile: every JSON case passes, the MessagePack object layout is pending',
    () {
      final report = reports[_objectsFile]!;
      expect(report.failures, isEmpty, reason: report.failures.join('\n'));
      expect(report.outOfScope, 0, reason: '${report.outOfScopeReasons}');
      expect(report.passed + report.pending, report.total);
      expect(report.passed, greaterThan(0));
      expect(report.pendingReasons.keys.toSet(), {
        markedPendingReason,
        msgPackPendingReason,
      });
    },
  );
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
