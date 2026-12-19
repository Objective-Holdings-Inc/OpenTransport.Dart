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
  'generic-instantiation-limit',
  'uninhabitable-type',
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
  'reserved-parameter-name',
  'nullable-operation-type',
  'problems-order',
  'roles-order',
  'parent-chain-too-deep',
};

/// The refusal cases of `refusals.json` that the generator does not compare, each with the reason. None: every case of the
/// pinned spec is compared, `generic-instantiation-limit` included.
const Map<String, String> notCompared = {};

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
      'unary:Rewind',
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
    expect(anonymous, hasLength(11));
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
      'members/Health',
      'members/Hello',
      'public/Chat',
      'public/Upload',
      'public/Watch',
      'public/Ping',
      'public/Register',
    });
  });

  test('anonymous.catalog.json: security is stored as written, not as effective roles (OT-CAT-100)', () async {
    final catalog = readCatalog(await readSpecFile('anonymous.catalog.json'));
    final members = catalog.services.firstWhere((s) => s.id == 'members');
    expect(members.security?.roles, ['User']);
    final health = members.operations.singleWhere((o) => o.name == 'Health');
    expect(health.security?.roles, isNull);
    expect(health.anonymous, isTrue);
    final account = members.hubs.firstWhere((h) => h.id == 'account');
    expect(account.security, isNull);
    final settings = account.operations.singleWhere(
      (o) => o.name == 'Settings',
    );
    expect(settings.security?.roles, ['Admin', 'User']);
    final welcome = members.hubs.firstWhere((h) => h.id == 'welcome');
    expect(welcome.security?.roles, isEmpty);
    final whoami = welcome.operations.singleWhere((o) => o.name == 'Whoami');
    expect(whoami.security, isNull);
    expect(whoami.anonymous, isFalse);
    final public = catalog.services.firstWhere((s) => s.id == 'public');
    expect(public.security, isNull);
  });

  // catalog.md section 5: `security` is an object, so a present `security` that is not one is `schema` at its pointer (a
  // null is not the same as absent). With a malformed hub `security` the hub's operations are not judged against a
  // parent: the one fault gives the one finding.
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
          // The `public` service omits security (deny-all) and one hub with anonymous operations.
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

  // catalog.md section 7: `record` is an object, so a present `record` that is not one is `schema` at its pointer (a null
  // is not the same as absent), as `security` is (issue 74).
  for (final (:name, :malformed) in [
    (name: 'null', malformed: null),
    (name: 'a string', malformed: 'Survey'),
    (name: 'an array', malformed: <Object?>[]),
  ]) {
    test(
      malformed == null
          ? 'a null record on a hub is refused as schema only (issue 74)'
          : 'a $name record on a hub is refused as schema only (a guard: '
                'the reader refused it before issue 74)',
      () async {
        final catalog = parseLosslessJson(
          await readSpecFile('rich.catalog.json'),
        ) as Map<String, Object?>;
        final service =
            (catalog['services']! as List<Object?>).first!
                as Map<String, Object?>;
        final hub =
            (service['hubs']! as List<Object?>)[1]! as Map<String, Object?>;
        expect(
          hub['record'],
          isNotNull,
          reason: 'the hub of the fixture has a record',
        );
        hub['record'] = malformed;
        try {
          readCatalog(encode(catalog));
          fail('a $name record was accepted');
        } on CatalogRefusal catch (e) {
          expect(
            [for (final f in e.findings) '${f.code} ${f.path}'],
            ['schema /services/0/hubs/1/record'],
          );
        }
      },
    );
  }

  // catalog.md section 3 and the schema: no key of a catalog takes JSON null except `clientDefault` of a nullable member, so
  // a present null is `schema` at its pointer and never read as absent (issue 76). The six keys of the issue first, then
  // every key and array item of four fixtures in the group after them.
  // `entry` is the kind of the type that owns the key, or null when an operation or the root owns it.
  for (final (:key, :target, :entry) in [
    (key: 'services', target: <Object>['services'], entry: null),
    (
      key: 'object parameters',
      target: <Object>['types', 1, 'parameters'],
      entry: 'object',
    ),
    (
      key: 'union members',
      target: <Object>['types', 7, 'members'],
      entry: 'union',
    ),
    (
      key: 'operation transports',
      target: <Object>['services', 0, 'operations', 0, 'transports'],
      entry: null,
    ),
    (
      key: 'operation problems',
      target: <Object>['services', 0, 'operations', 0, 'problems'],
      entry: null,
    ),
    (
      key: 'operation parameters',
      target: <Object>['services', 0, 'operations', 0, 'parameters'],
      entry: null,
    ),
  ]) {
    test(
      'a null $key is schema at its pointer and nothing else (issue 76)',
      () async {
        final catalog = parseLosslessJson(
          await readSpecFile('rich.catalog.json'),
        ) as Map<String, Object?>;
        Object? node = catalog;
        for (final step in target.take(target.length - 1)) {
          node = node is List<Object?>
              ? node[step as int]
              : (node! as Map<String, Object?>)[step as String];
        }
        final owner = node! as Map<String, Object?>;
        expect(owner.containsKey(target.last), isTrue);
        expect(
          owner['entry'],
          entry,
          reason: 'the fixture entry is the kind this case is about',
        );
        owner[target.last as String] = null;
        try {
          readCatalog(encode(catalog));
          fail('a null $key was accepted');
        } on CatalogRefusal catch (e) {
          expect(
            [for (final f in e.findings) '${f.code} ${f.path}'],
            ['schema /${target.join('/')}'],
          );
        }
      },
    );
  }

  group('a null value is refused where it stands (issue 76)', () {
    for (final fixture in [
      'rich.catalog.json',
      'objects.catalog.json',
      'anonymous.catalog.json',
      'client-defaults.catalog.json',
    ]) {
      test('every key and array item of $fixture', () async {
        final text = await readSpecFile(fixture);
        // The places a null can stand: each key of an object and each item of an array, except a `clientDefault` of
        // a member whose type is `nullable<...>`, which is null by rule (OT-CAT-110), and an operation's
        // `security.roles`, which is the anonymous marker (OT-CAT-120).
        final targets = <List<Object>>[];
        void walk(Object? node, List<Object> path) {
          if (node is Map<String, Object?>) {
            for (final entry in node.entries) {
              final nullableDefault =
                  entry.key == 'clientDefault' &&
                  '${node['type']}'.startsWith('nullable<');
              final operationRoles =
                  entry.key == 'roles' &&
                  path.length >= 3 &&
                  path[path.length - 1] == 'security' &&
                  path[path.length - 3] == 'operations';
              if (!nullableDefault && !operationRoles) {
                targets.add([...path, entry.key]);
              }
              walk(entry.value, [...path, entry.key]);
            }
          } else if (node is List<Object?>) {
            for (var i = 0; i < node.length; i++) {
              targets.add([...path, i]);
              walk(node[i], [...path, i]);
            }
          }
        }

        walk(parseLosslessJson(text), const []);
        expect(targets.length, greaterThan(40));
        final problems = <String>[];
        for (final target in targets) {
          final catalog = parseLosslessJson(text);
          Object? owner = catalog;
          for (final step in target.take(target.length - 1)) {
            owner = owner is List<Object?>
                ? owner[step as int]
                : (owner! as Map<String, Object?>)[step as String];
          }
          final last = target.last;
          if (owner is List<Object?>) {
            owner[last as int] = null;
          } else {
            (owner! as Map<String, Object?>)[last as String] = null;
          }
          final at = '/${target.join('/')}';
          try {
            readCatalog(encode(catalog));
            problems.add('$at was read');
          } on CatalogRefusal catch (e) {
            if (!e.findings.any((f) => f.path == at)) {
              problems.add(
                '$at: ${[for (final f in e.findings) '${f.code} ${f.path}']}',
              );
            }
          }
        }
        expect(
          problems,
          isEmpty,
          reason: 'a null must be refused at its own pointer',
        );
      });
    }
  });

  // OT-CAT-022 (issue 122): a type expression of more than 130 syntactic levels is refused before it is built, so that the
  // recursive parser never uses the stack for a hostile text.
  group('the parse-depth guard of a type expression (OT-CAT-022)', () {
    String catalogWith(String type) =>
        '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[{"name":"T","entry":"object","members":[{"name":"m","type":"$type","position":0}]}],"services":[]}';

    List<String> findingsOf(String type) {
      try {
        readCatalog(catalogWith(type));
      } on CatalogRefusal catch (e) {
        return [for (final f in e.findings) '${f.code} ${f.path}'];
      }
      return const [];
    }

    test('a text of 100,000 levels is refused at once by the length of a type text (OT-CAT-052), before any parser reads it', () {
      final text = '${'list<' * 100000}int32${'>' * 100000}';
      final clock = Stopwatch()..start();
      expect(findingsOf(text), ['schema /types/0/members/0/type']);
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('64 lists with a nullable above each, 129 syntactic levels, are accepted: the guard refuses depth, not what a valid type has', () {
      final type = '${'nullable<list<' * 64}int32${'>>' * 64}';
      expect(findingsOf(type), isEmpty);
    });

    test('131 syntactic levels are refused as too deep, and 130 are read before the depth of OT-CAT-053 judges them', () {
      String levels(int count) =>
          '${'nullable<' * (count - 1)}int32${'>' * (count - 1)}';
      expect(findingsOf(levels(131)), [
        'type-nesting-too-deep /types/0/members/0/type',
      ]);
      // 130 levels pass the guard of the text; nullables do not count toward the 64 of OT-CAT-053.
      expect(
        findingsOf(levels(130)),
        isNot(contains('type-nesting-too-deep /types/0/members/0/type')),
      );
    });
  });

  // Issue 78: long parent chains. The time bounds are in generator_slow_test.dart.
  group('long parent chains (issue 78)', () {
    String catalogOf(List<String> types) =>
        '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[${types.join(',')}],"services":[]}';

    String chain(int length) => catalogOf([
      for (var i = 0; i < length; i++)
        '{"name":"T$i","entry":"object",${i == 0 ? '' : '"parent":"T${i - 1}",'}${i == length - 1 ? '' : '"abstract":true,'}"members":[{"name":"m$i","type":"int32","position":$i}]}',
    ]);

    test(
      'a chain of 65 types, 64 ancestors for the last, is read (OT-CAT-021)',
      () {
        expect(readCatalog(chain(65)).types, hasLength(65));
      },
    );

    test('a chain of 3000 types is refused once, at the first type with 65 ancestors (OT-CAT-021)', () {
      expect(
        () => readCatalog(chain(3000)),
        throwsA(
          isA<CatalogRefusal>().having(
            (e) => [for (final f in e.findings) '${f.code} ${f.path}'],
            'findings',
            ['parent-chain-too-deep /types/65/parent'],
          ),
        ),
      );
    });

    test('parent-cycle is reported at the types on a cycle and at no type that '
        'only leads into one (a guard: the walk before issue 78 did the same)', () {
      String object(String name, String? parent) =>
          '{"name":"$name","entry":"object","abstract":true,${parent == null ? '' : '"parent":"$parent",'}"members":[]}';
      try {
        readCatalog(
          catalogOf([
            // A, B and C are each other's ancestors; D and E lead into the cycle; F is a plain root.
            object('A', 'C'),
            object('B', 'A'),
            object('C', 'B'),
            object('D', 'A'),
            object('E', 'D'),
            object('F', null),
          ]),
        );
        fail('a cycle was accepted');
      } on CatalogRefusal catch (e) {
        expect(
          [
            for (final f in e.findings)
              if (f.code == 'parent-cycle') f.path,
          ],
          ['/types/0/parent', '/types/1/parent', '/types/2/parent'],
        );
      }
    });
  });

  // OT-CAT-023: a union has a value when one of its cases has, and a case that has the union as its parent needs the
  // union's own members. The shared vectors hold only object cycles; these are the union rules.
  group('finite values of unions (OT-CAT-023)', () {
    /// A union of [cases] (type names), ids and tags in the order of the ids' bytes as OT-CAT-040 has them.
    String union(String name, List<String> cases, {String members = ''}) {
      final sorted = [...cases]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      final entries = [
        for (var i = 0; i < sorted.length; i++)
          '{"id":"${sorted[i].toLowerCase()}","type":"${sorted[i]}","tag":$i}',
      ];
      return '{"name":"$name","entry":"union","cases":[${entries.join(',')}]${members.isEmpty ? '' : ',"members":[$members]'}}';
    }

    /// A case of [parent]; [needs] is the type of its one required member, or null for no member.
    String caseOf(String name, String parent, {String? needs}) =>
        '{"name":"$name","entry":"object","parent":"$parent","members":[${needs == null ? '' : '{"name":"next","type":"$needs","position":${needs == parent ? 1 : 0}}'}]}';

    List<String> findingsOf(String types) {
      try {
        readCatalog(
          '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[$types],"services":[]}',
        );
      } on CatalogRefusal catch (e) {
        return [for (final f in e.findings) '${f.code} ${f.path}'];
      }
      return const [];
    }

    test('a union with one case that has a value has one, and only the case without is refused', () {
      expect(
        findingsOf(
          [
            union('Shape', ['Flat', 'Bad']),
            caseOf('Flat', 'Shape'),
            caseOf('Bad', 'Shape', needs: 'Bad'),
          ].join(','),
        ),
        ['uninhabitable-type /types/2'],
      );
    });

    test('a union whose cases all have no value is refused with them', () {
      expect(
        findingsOf(
          [
            union('Shape', ['Left', 'Right']),
            caseOf('Left', 'Shape', needs: 'Left'),
            caseOf('Right', 'Shape', needs: 'Right'),
          ].join(','),
        ),
        [
          'uninhabitable-type /types/0',
          'uninhabitable-type /types/1',
          'uninhabitable-type /types/2',
        ],
      );
    });

    test('a case that needs a member of its union parent that needs the case has no value', () {
      // U holds a member `x` of type C, and C has U as its parent: C needs the members of U, which need C.
      expect(
        findingsOf(
          [
            union('U', ['C'], members: '{"name":"x","type":"C","position":0}'),
            caseOf('C', 'U'),
          ].join(','),
        ),
        ['uninhabitable-type /types/0', 'uninhabitable-type /types/1'],
      );
    });

    test(
      'a record that holds a list of itself through a template has a value',
      () {
        // The example of OT-CAT-023: `Tree` with a member `Page<Tree>` has the value whose list is empty.
        expect(
          findingsOf(
            [
              '{"name":"Page","entry":"object","parameters":["T"],"members":[{"name":"items","type":"list<T>","position":0}]}',
              '{"name":"Tree","entry":"object","members":[{"name":"kids","type":"Page<Tree>","position":0}]}',
            ].join(','),
          ),
          isEmpty,
        );
      },
    );
  });

  test(
    'refusals.json is the C32 catalog (456 cases, named C32 ids present)',
    () async {
      final cases =
          (parseLosslessJson(await readSpecFile('refusals.json'))
                  as Map<String, Object?>)['cases']!
              as List<Object?>;
      final ids = {
        for (final raw in cases)
          (raw! as Map<String, Object?>)['id']! as String,
      };
      expect(cases, hasLength(456));
      expect(
        ids,
        containsAll({
          'anonymous-legacy-marker',
          'security-malformed.hub-roles-null',
          'security-malformed.operation-null',
          'security-malformed.operation-roles-false',
          'security-malformed.operation-roles-number',
          'security-malformed.operation-roles-object',
          'security-malformed.operation-roles-string',
          'security-malformed.operation-roles-with-a-duplicate',
          'security-malformed.operation-roles-with-null',
          'invalid-name.operation-role',
          'roles-order.operation',
        }),
      );
    },
  );

  test(
    'pairs.json lists 63 cases and the named C32 drift ids are present',
    () async {
      final cases =
          (parseLosslessJson(await readSpecFile('pairs.json'))
                  as Map<String, Object?>)['cases']!
              as List<Object?>;
      final ids = {
        for (final raw in cases)
          (raw! as Map<String, Object?>)['id']! as String,
      };
      expect(cases, hasLength(63));
      expect(
        ids,
        containsAll({
          'drift.anonymous-marker-added',
          'drift.operation-roles-empty-to-null',
          'drift.service-omitted-to-empty-roles',
        }),
      );
    },
  );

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
