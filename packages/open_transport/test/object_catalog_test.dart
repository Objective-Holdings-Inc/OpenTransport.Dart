// The member order and position rule of OT-WIRE-523 and OT-WIRE-524, computed by the runner from the
// fixture (never read from it) and checked against the `position` the fixture carries, and the
// generator diagnostics of `vectors/generator-diagnostics.json` run as a pure function of the same
// rule. The test code holds a small, plain implementation of the rule; the library has none.
@TestOn('vm || wasm')
library;

import 'dart:convert';

import 'package:test/test.dart';

import 'support/catalog.dart';
import 'support/spec_source.dart';
import 'support/spec_source_loader.dart';

void main() {
  late SpecSource source;
  late String fixtureText;

  setUpAll(() async {
    source = await openSpecSource();
    fixtureText = await source.read('fixture.opentransport.json');
  });

  test('every position of the fixture is the rank OT-WIRE-523 gives', () {
    final catalog = Catalog.parse(fixtureText);
    final Map<String, List<String>> expected = {
      // Worked example 1 of the spec (a hierarchy of three levels).
      'Leaf': ['id', 'kind', 'createdAt', 'zoom', 'note', 'title'],
      // Worked example 2 (names and orders in one level).
      'Ordered': ['beta', 'zeta', 'aB', 'alpha', 'mid'],
      'Flat5': ['alpha', 'beta', 'delta', 'epsilon', 'gamma'],
      'Page': ['items', 'next', 'total'],
    };
    for (final entry in expected.entries) {
      expect(
        [for (final m in catalog.membersOf(entry.key)) m.name],
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('a position that differs from its rank fails the runner', () {
    final fixture = jsonDecode(fixtureText) as Map<String, Object?>;
    final flat5 = (fixture['types']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((t) => t['name'] == 'Flat5');
    final alpha = (flat5['members']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((m) => m['name'] == 'alpha');
    alpha['position'] = 3;
    expect(
      () => Catalog.parse(jsonEncode(fixture)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          allOf(contains('Flat5.alpha'), contains('position 3')),
        ),
      ),
    );
  });

  test('the base type members are a fixed prefix of every subtype', () {
    final catalog = Catalog.parse(fixtureText);
    final root = [for (final m in catalog.membersOf('Root')) m.name];
    final mid = [for (final m in catalog.membersOf('Mid')) m.name];
    final leaf = [for (final m in catalog.membersOf('Leaf')) m.name];
    expect(mid.take(root.length), root);
    expect(leaf.take(mid.length), mid);
  });

  test('generator-diagnostics.json: every case is judged as the file says', () async {
    final file = jsonDecode(
      await source.read('generator-diagnostics.json'),
    ) as Map<String, Object?>;
    final cases = (file['cases']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(cases, isNotEmpty);
    final failures = <String>[];
    var refused = 0;
    var accepted = 0;
    for (final c in cases) {
      final types = [
        for (final t
            in (c['types']! as List<Object?>).cast<Map<String, Object?>>())
          TypeDecl(t['name']! as String, [
            for (final m
                in (t['members']! as List<Object?>)
                    .cast<Map<String, Object?>>())
              MemberDecl(
                m['name']! as String,
                m['type']! as String,
                order: m['order'] as int?,
                position: m['position'] as int?,
              ),
          ], parent: t['parent'] as String?),
      ];
      final diagnostic = diagnose(types);
      if (c['expect'] == 'refuse') {
        refused++;
        if (diagnostic != c['diagnostic']) {
          failures.add(
            '${c['id']}: gave $diagnostic, expected ${c['diagnostic']}',
          );
        }
      } else {
        accepted++;
        final names = [
          for (final m in memberOrder(c['positionsOf']! as String, {
            for (final t in types) t.name: t,
          }))
            m.name,
        ];
        final expected = (c['positions']! as List<Object?>).cast<String>();
        if (diagnostic != null || names.join(',') != expected.join(',')) {
          failures.add(
            '${c['id']}: accepted=${diagnostic == null} positions $names, expected $expected',
          );
        }
      }
    }
    print(
      'generator-diagnostics.json: total ${cases.length}, refused as expected ${refused - failures.length}, '
      'accepted with the right positions $accepted, failed ${failures.length}',
    );
    expect(failures, isEmpty, reason: failures.join('\n'));
    expect(cases.length, refused + accepted);
  });

  test('the diagnostics check can fail: a wrong diagnostic is caught', () {
    final types = [
      const TypeDecl('A', [
        MemberDecl('a', 'int32', order: 1),
        MemberDecl('b', 'int32', order: 1),
      ]),
    ];
    expect(diagnose(types), 'duplicate-order');
    expect(diagnose(types), isNot('negative-order'));
  });

  test('a fixture type is accepted by the diagnostics it is held to', () {
    final catalog = Catalog.parse(fixtureText);
    final types = [
      for (final name in ['Root', 'Mid', 'Leaf', 'Ordered', 'Flat5', 'Page'])
        TypeDecl(name, [
          for (final m in catalog.object(name)!.decl.members)
            MemberDecl(m.name, m.type, order: m.order, position: m.position),
        ], parent: catalog.object(name)!.decl.parent),
    ];
    expect(diagnose(types), isNull);
  });
}
