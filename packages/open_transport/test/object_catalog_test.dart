// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The member order and position rule of OT-WIRE-523 and OT-WIRE-524, computed by the runner from the
// fixture (never read from it) and checked against the `position` the fixture carries, and the
// generator diagnostics of `vectors/generator-diagnostics.json` run as a pure function of the same
// rule. The test code holds a small, plain implementation of the rule; the library has none.
@TestOn('vm || wasm')
library;

import 'dart:convert';

import 'package:test/test.dart';

import 'support/catalog.dart';
import 'support/lossless_json.dart';
import 'support/spec_source.dart';
import 'support/spec_source_loader.dart';

void main() {
  late SpecSource source;
  late String fixtureText;

  setUpAll(() async {
    source = await openSpecSource();
    fixtureText = await source.read('objects.catalog.json');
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
    final fixture = parseLosslessJson(fixtureText)! as Map<String, Object?>;
    final flat5 = (fixture['types']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((t) => t['name'] == 'Flat5');
    final alpha = (flat5['members']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((m) => m['name'] == 'alpha');
    alpha['position'] = BigInt.from(3);
    expect(
      () => Catalog.parse(encodeLosslessJson(fixture)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          allOf(contains('Flat5.alpha'), contains('position 3')),
        ),
      ),
    );
  });

  test('the tag of every union case of the fixture is the rank of its id by UTF-8 bytes', () {
    final catalog = Catalog.parse(fixtureText);
    expect(
      [for (final c in catalog.union('Shape')!.cases) c.id],
      ['circle', 'square'],
    );
  });

  test('a tag that differs from its rank fails the runner', () {
    final fixture = parseLosslessJson(fixtureText)! as Map<String, Object?>;
    final shape = (fixture['types']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((t) => t['name'] == 'Shape');
    final circle = (shape['cases']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((c) => c['id'] == 'circle');
    circle['tag'] = BigInt.one;
    expect(
      () => Catalog.parse(encodeLosslessJson(fixture)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          allOf(contains('Shape.circle'), contains('tag 1')),
        ),
      ),
    );
  });

  // OT-CAT-040: a union is the abstract base of its cases, so its own members are the first level of every case and take
  // the first ranks of OT-WIRE-523. The fixture's `Shape` has none; these two tests give it one.
  group('the own members of a union are the first level of its cases', () {
    Map<String, Object?> typeNamed(Map<String, Object?> fixture, String name) =>
        (fixture['types']! as List<Object?>)
            .cast<Map<String, Object?>>()
            .firstWhere((t) => t['name'] == name);

    Map<String, Object?> shapeWithMember({required bool shiftCases}) {
      final fixture = parseLosslessJson(fixtureText)! as Map<String, Object?>;
      typeNamed(fixture, 'Shape')['members'] = [
        {'name': 'z', 'type': 'int32', 'position': BigInt.zero},
      ];
      if (shiftCases) {
        for (final name in ['Circle', 'Square']) {
          for (final m
              in (typeNamed(fixture, name)['members']! as List<Object?>)
                  .cast<Map<String, Object?>>()) {
            m['position'] = (m['position']! as BigInt) + BigInt.one;
          }
        }
      }
      return fixture;
    }

    test('they come first in every case, and the positions of the case members follow them', () {
      final catalog = Catalog.parse(
        encodeLosslessJson(shapeWithMember(shiftCases: true)),
      );
      for (final name in ['Circle', 'Square']) {
        expect(catalog.membersOf(name).first.name, 'z', reason: name);
      }
    });

    test('a case whose positions ignore them is refused', () {
      expect(
        () => Catalog.parse(
          encodeLosslessJson(shapeWithMember(shiftCases: false)),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('Circle.label'), contains('position 0')),
          ),
        ),
      );
    });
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
      final entries = (c['types']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final types = [
        for (final t in entries)
          if (t['entry'] != 'union')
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
      final unions = [
        for (final t in entries)
          if (t['entry'] == 'union')
            UnionDecl(t['name']! as String, [
              for (final k
                  in (t['cases']! as List<Object?>)
                      .cast<Map<String, Object?>>())
                (id: k['id']! as String, type: k['type']! as String),
            ]),
      ];
      final diagnostic = diagnose(types, unions: unions);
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

  test('a union case id outside the wire-name pattern is invalid-case-id', () {
    const objects = [
      TypeDecl('A', [MemberDecl('a', 'int32')]),
    ];
    for (final id in ['Square', '', 'a_b', '1a', '\u00e9lan']) {
      expect(
        diagnose(
          objects,
          unions: [
            UnionDecl('U', [(id: 'circle', type: 'A'), (id: id, type: 'A')]),
          ],
        ),
        'invalid-case-id',
        reason: id,
      );
    }
    expect(
      diagnose(
        objects,
        unions: [
          const UnionDecl('U', [(id: 'aB9', type: 'A')]),
        ],
      ),
      isNull,
    );
  });

  test('the case ids of the fixture unions are accepted', () {
    final catalog = Catalog.parse(fixtureText);
    final fixture = parseLosslessJson(fixtureText)! as Map<String, Object?>;
    final unions = [
      for (final t
          in (fixture['types']! as List<Object?>).cast<Map<String, Object?>>())
        if (t['entry'] == 'union') catalog.union(t['name']! as String)!,
    ];
    expect(unions, isNotEmpty);
    expect(
      diagnose(
        const [],
        unions: [for (final u in unions) UnionDecl(u.name, u.cases)],
      ),
      isNull,
    );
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
