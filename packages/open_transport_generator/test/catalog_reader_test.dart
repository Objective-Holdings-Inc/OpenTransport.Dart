// The catalog reader: the fixtures of the spec are accepted, the lossless integers are exact, and every refusal
// case of `refusals.json` that falls within the generator's checks is reported with the same code at the same
// pointer.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/spec_files.dart';

/// The codes the generator reports; every other code of `catalog.md` section 12 belongs to `CatalogCheck`.
const Set<String> implemented = {
  'schema',
  'unsupported-format',
  'invalid-type-name',
  'invalid-member-name',
  'invalid-case-id',
  'invalid-name',
  'duplicate-type-name',
  'parameter-shadows-type',
  'duplicate-parameter',
  'duplicate-order',
  'negative-order',
  'duplicate-member-name',
  'invalid-position',
  'unknown-type',
  'parent-not-object',
  'parent-cycle',
  'parent-not-abstract',
  'abstract-type-used',
  'arity-mismatch',
  'duplicate-enum-name',
  'duplicate-enum-value',
  'enum-value-range',
  'flags-negative-value',
  'union-tag',
  'case-order',
  'duplicate-case-id',
  'duplicate-case-type',
  'case-not-object',
  'union-case-not-derived',
  'union-subtype-not-case',
  'case-of-two-unions',
  'invalid-type-expression',
  'non-canonical-type-expression',
  'banned-kind',
  'nested-nullable',
  'redundant-nullable',
  'invalid-map-key',
  'non-regular-generic',
  'reserved-type-name',
  'generated-name-collision',
  'reserved-member-name',
  'member-named-as-its-type',
  'name-case-collision',
  'reserved-word',
  'member-named-as-type-parameter',
  'case-id-not-type-name',
  'invalid-text',
  'type-nesting-too-deep',
  'reserved-type-parameter-name',
  'invalid-closed-use',
  'duplicate-closed-use',
  'closed-use-order',
  'redundant-closed-use',
  'generic-argument-is-collection',
  'nullable-type-parameter',
  'client-default-ineligible',
  'client-default-not-constant',
  'client-default-missing',
  'client-default-kind',
  'client-default-range',
  'client-default-undeclared',
  'client-default-on-read',
  'client-default-not-request',
  'duplicate-service-id',
  'duplicate-hub-id',
  'duplicate-mount',
  'duplicate-path',
  'duplicate-path-parameter',
  'duplicate-operation-name',
  'invalid-pattern',
  'invalid-parameter-type',
  'invalid-method',
  'invalid-transports',
  'invalid-record-type',
  'invalid-record-operation',
  'record-operation-missing',
  'request-not-allowed',
  'request-required',
  'path-parameter-mismatch',
  'path-case-collision',
  'push-outside-hub',
  'reserved-pattern',
  'mount-required',
};

/// Writes a value of the lossless parser back as JSON text, integers exactly.
String encode(Object? value) => switch (value) {
  null => 'null',
  final BigInt v => v.toString(),
  final String v => jsonEncode(v),
  final bool v => '$v',
  final List<Object?> v => '[${v.map(encode).join(',')}]',
  final Map<String, Object?> v =>
    '{${v.entries.map((e) => '${jsonEncode(e.key)}:${encode(e.value)}').join(',')}}',
  final NonIntegerNumber v => v.text,
  _ => throw ArgumentError('not a JSON value: $value'),
};

void main() {
  test('the spec fixtures the generator reads are accepted', () async {
    for (final name in [
      'minimal',
      'objects',
      'rich',
      'client-defaults',
      'duplex-hub',
    ]) {
      final catalog = readCatalog(await readSpecFile('$name.catalog.json'));
      expect(catalog.format, '1.0', reason: name);
    }
  });

  test('refusals.json: the findings within the implemented codes are reported exactly', () async {
    // refusals.json holds integers above 2^63, so it is read with the lossless parser too.
    final cases =
        (parseLosslessJson(await readSpecFile('refusals.json'))
                as Map<String, Object?>)['cases']!
            as List<Object?>;
    final problems = <String>[];
    var compared = 0;
    for (final raw in cases) {
      final c = raw! as Map<String, Object?>;
      final expected = {
        for (final f
            in (c['expect']! as List<Object?>).cast<Map<String, Object?>>())
          if (implemented.contains(f['code'])) '${f['code']} ${f['path']}',
      };
      final text = c['catalogText'] as String? ?? encode(c['catalog']);
      var actual = <String>{};
      try {
        readCatalog(text);
      } on CatalogRefusal catch (e) {
        actual = {for (final f in e.findings) '${f.code} ${f.path}'};
      }
      if (c['id'] == 'generic-instantiation-limit') {
        // CatalogCheck also reports the templates that exceed the limit; the generator stops at the use.
        expect(
          actual.where((f) => f.startsWith('generic-instantiation-limit ')),
          isNotEmpty,
        );
        continue;
      }
      if (expected.isEmpty && actual.isEmpty) {
        continue;
      }
      compared++;
      if (!(expected.length == actual.length && expected.containsAll(actual))) {
        problems.add(
          '${c['id']}: expected ${expected.toList()..sort()} got ${actual.toList()..sort()}',
        );
      }
    }
    print('compared $compared of ${cases.length} refusal cases');
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
