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
  'anonymous-on-push',
  'anonymous-on-record',
  'anonymous-with-roles',
};

/// The refusal cases of `refusals.json` that the generator does not compare, each with the reason.
const Map<String, String> notCompared = {
  'generic-instantiation-limit': 'CatalogCheck also reports the templates that exceed the limit; the generator stops at the use, and the run asserts that it reports the limit',
  'generic-instantiation-limit.branching-chain-of-thirty': 'the generator accepts this catalog: the code is not in implemented because the limit is not enforced for this shape, a conformance gap and not a check',
  'uninhabitable-type': 'the generator has no such code and accepts this catalog: a conformance gap and not a check',
  'uninhabitable-type.required-through-a-generic': 'the generator has no such code and accepts this catalog: a conformance gap and not a check',
};

/// The cases of the spec for a value that ends in a line feed or holds a non-ASCII digit where a pattern is matched.
const Set<String> patternVectors = {
  'schema.format-ends-in-a-line-feed',
  'schema.format-with-a-non-ascii-digit',
  'schema.api-version-ends-in-a-line-feed',
  'schema.type-expression-ends-in-a-line-feed',
  'invalid-type-name.ends-in-a-line-feed',
  'invalid-member-name.ends-in-a-line-feed',
  'invalid-case-id.ends-in-a-line-feed',
  'invalid-name.enum-member-ends-in-a-line-feed',
  'invalid-name.type-parameter-ends-in-a-line-feed',
  'invalid-name.service-id-ends-in-a-line-feed',
  'invalid-name.operation-name-ends-in-a-line-feed',
  'invalid-name.path-parameter-ends-in-a-line-feed',
  'invalid-pattern.service-ends-in-a-line-feed',
  'invalid-pattern.hub-ends-in-a-line-feed',
  'invalid-pattern.operation-ends-in-a-line-feed',
  'invalid-pattern.mount-ends-in-a-line-feed',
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
      'anonymous',
      'session-only-hub',
    ]) {
      final catalog = readCatalog(await readSpecFile('$name.catalog.json'));
      expect(catalog.format, '1.0', reason: name);
    }
  });

  test('session-only-hub.catalog.json: the hub operations that list the session pair only are read, none lists rest', () async {
    final catalog = readCatalog(
      await readSpecFile('session-only-hub.catalog.json'),
    );
    final service = catalog.services.single;
    final hub = service.hubs.single;
    final sessionOnly = {
      for (final op in hub.operations)
        if (!op.transports.contains('rest')) '${op.shape}:${op.name}',
    };
    expect(sessionOnly, {
      'server-stream:Follow',
      'unary:Latest',
      'client-stream:Submit',
      'duplex:Watch',
    });
    for (final op in hub.operations) {
      expect(op.isSession, isTrue, reason: op.name);
    }
    // Outside a hub the same shape still lists rest.
    expect(
      service.operations.firstWhere((op) => op.name == 'Health').transports,
      ['rest'],
    );
  });

  test('a non-duplex operation without rest outside a hub is refused with the message of the shared validator', () async {
    final cases =
        (parseLosslessJson(await readSpecFile('refusals.json'))
                as Map<String, Object?>)['cases']!
            as List<Object?>;
    final ids = [
      'invalid-transports.unary-without-rest',
      'invalid-transports.server-stream-without-rest',
      'invalid-transports.client-stream-without-rest',
    ];
    for (final id in ids) {
      final c = cases.cast<Map<String, Object?>>().singleWhere(
        (c) => c['id'] == id,
      );
      final expected = (c['expect']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .single;
      try {
        readCatalog(c['catalogText'] as String? ?? encode(c['catalog']));
        fail('$id was accepted');
      } on CatalogRefusal catch (e) {
        expect(e.findings, hasLength(1), reason: id);
        expect(e.findings.single.code, expected['code'], reason: id);
        expect(e.findings.single.path, expected['path'], reason: id);
        expect(e.findings.single.message, expected['message'], reason: id);
      }
    }
  });

  // OT-WIRE-420 (design lock C18): a `uri` is a member, a list item, a map value or a nullable, and never a map key, a
  // path parameter or a `clientDefault`. The three refusal cases are named here so that the comparison of the whole
  // file below cannot pass by skipping them.
  test('a uri as a map key, a path parameter or a clientDefault is refused with the code and the path of the spec', () async {
    final cases =
        (parseLosslessJson(await readSpecFile('refusals.json'))
                as Map<String, Object?>)['cases']!
            as List<Object?>;
    for (final id in [
      'invalid-map-key.uri',
      'invalid-parameter-type.uri',
      'client-default-ineligible.uri',
    ]) {
      final c = cases.cast<Map<String, Object?>>().singleWhere(
        (c) => c['id'] == id,
      );
      final expected = (c['expect']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .single;
      try {
        readCatalog(c['catalogText'] as String? ?? encode(c['catalog']));
        fail('$id was accepted');
      } on CatalogRefusal catch (e) {
        expect(e.findings, hasLength(1), reason: id);
        expect(e.findings.single.code, expected['code'], reason: id);
        expect(e.findings.single.path, expected['path'], reason: id);
      }
    }
  });

  test('every anonymous-* case of refusals.json is reported exactly, all of its codes included', () async {
    // The generator reports every code of these cases (OT-CAT-120 and 121), so no code is left out of the
    // comparison: a case that is accepted, or that reports another set, fails here.
    final cases =
        (parseLosslessJson(await readSpecFile('refusals.json'))
                as Map<String, Object?>)['cases']!
            as List<Object?>;
    final anonymous = [
      for (final raw in cases)
        if ((raw! as Map<String, Object?>)['id']! as String case final id
            when id.startsWith('anonymous-'))
          raw as Map<String, Object?>,
    ];
    expect(anonymous, hasLength(18));
    final problems = <String>[];
    for (final c in anonymous) {
      final expected = {
        for (final f
            in (c['expect']! as List<Object?>).cast<Map<String, Object?>>())
          '${f['code']} ${f['path']}',
      };
      var actual = <String>{};
      try {
        readCatalog(c['catalogText'] as String? ?? encode(c['catalog']));
      } on CatalogRefusal catch (e) {
        actual = {for (final f in e.findings) '${f.code} ${f.path}'};
      }
      if (!(expected.length == actual.length && expected.containsAll(actual))) {
        problems.add(
          '${c['id']}: expected ${expected.toList()..sort()} got ${actual.toList()..sort()}',
        );
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('anonymous.catalog.json: the marker is read on exactly the marked operations', () async {
    final catalog = readCatalog(await readSpecFile('anonymous.catalog.json'));
    final marked = {
      for (final service in catalog.services)
        for (final op in [
          ...service.operations,
          for (final hub in service.hubs) ...hub.operations,
        ])
          if (op.anonymous) '${service.id}/${op.name}',
    };
    expect(marked, {
      'members/Hello',
      'public/Chat',
      'public/Upload',
      'public/Watch',
      'public/Ping',
      'public/Register',
    });
  });

  // catalog.md section 5: `security` is an object, so a present `security` that is not one is `schema` at its pointer (a
  // null is not the same as absent). With a malformed hub `security` the hub's operations are not judged against the
  // service's roles: the one fault gives the one finding, not an `anonymous-with-roles` next to it.
  for (final (:name, :malformed) in [
    (name: 'null', malformed: null),
    (name: 'a string', malformed: 'roles'),
    (name: 'an array', malformed: <Object?>[]),
  ]) {
    test(
      'a $name security on a service or a hub is refused as schema only (issues 45, 46)',
      () async {
        for (final owner in ['service', 'hub']) {
          final catalog = parseLosslessJson(
            await readSpecFile('anonymous.catalog.json'),
          ) as Map<String, Object?>;
          // The `public` service has no roles and one hub with anonymous operations; give it roles so that a hub
          // that falls back to them would also report `anonymous-with-roles`.
          final service =
              (catalog['services']! as List<Object?>)[1]!
                  as Map<String, Object?>;
          service['security'] = {
            'roles': ['Admin'],
          };
          final hub =
              (service['hubs']! as List<Object?>).single!
                  as Map<String, Object?>;
          (owner == 'service' ? service : hub)['security'] = malformed;
          final path = owner == 'service'
              ? '/services/1/security'
              : '/services/1/hubs/0/security';
          try {
            readCatalog(encode(catalog));
            fail('a $name security on a $owner was accepted');
          } on CatalogRefusal catch (e) {
            expect(
              [for (final f in e.findings) '${f.code} ${f.path}'],
              ['schema $path'],
              reason: '$name on a $owner',
            );
          }
        }
      },
    );
  }

  test('refusals.json: the findings within the implemented codes are reported exactly', () async {
    // refusals.json holds integers above 2^63, so it is read with the lossless parser too.
    final cases =
        (parseLosslessJson(await readSpecFile('refusals.json'))
                as Map<String, Object?>)['cases']!
            as List<Object?>;
    final problems = <String>[];
    final comparedIds = <String>{};
    final skippedIds = <String>{};
    for (final raw in cases) {
      final c = raw! as Map<String, Object?>;
      final id = c['id']! as String;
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
      if (id == 'generic-instantiation-limit') {
        // CatalogCheck also reports the templates that exceed the limit; the generator stops at the use.
        final reported = actual.where(
          (f) => f.startsWith('generic-instantiation-limit '),
        );
        final specFindings = {
          for (final f
              in (c['expect']! as List<Object?>).cast<Map<String, Object?>>())
            '${f['code']} ${f['path']}',
        };
        expect(reported, isNotEmpty);
        expect(specFindings.containsAll(reported), isTrue, reason: '$reported');
        skippedIds.add(id);
        continue;
      }
      if (expected.isEmpty && actual.isEmpty) {
        skippedIds.add(id);
        continue;
      }
      comparedIds.add(id);
      if (!(expected.length == actual.length && expected.containsAll(actual))) {
        problems.add(
          '$id: expected ${expected.toList()..sort()} got ${actual.toList()..sort()}',
        );
      }
    }
    print(
      'compared ${comparedIds.length} of ${cases.length} refusal cases; not compared: ${skippedIds.toList()..sort()}',
    );
    // A case that is not compared is named in notCompared with its reason; a new one fails instead of hiding in the
    // difference.
    expect(
      skippedIds,
      notCompared.keys.toSet(),
      reason: 'every case that is not compared is listed in notCompared',
    );
    // Patterns are matched as ECMA-262 does (`$` is the end of the text, `[0-9]` the ASCII digits): the sixteen vectors
    // of issue 40 are compared, not skipped.
    expect(
      comparedIds.containsAll(patternVectors),
      isTrue,
      reason: '${patternVectors.difference(comparedIds)} not compared',
    );
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
