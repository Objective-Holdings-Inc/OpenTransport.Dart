// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The catalog's arrays are unordered (`catalog.md` section 4): `types` and `members` (of an object, a union, an enum). The
// (the `cases` of a union are ordered by tag, `case-order`). The generated files must be byte-identical, in content, in names (the public member aliases) and in the
// order of the file listing, whatever order a producer wrote them in (review round 4, NB-C). `closedUses` and
// `parameters` are ordered by the spec and are not permuted.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/mini_catalog.dart';
import 'support/spec_files.dart';

/// [text] with the arrays `types`, `members` and `cases` in another order: reversed when [random] is null, shuffled
/// otherwise. Integers stay exact.
String permuted(String text, Random? random) {
  Object? walk(Object? node, String? key) {
    if (node is Map<String, Object?>) {
      return {for (final e in node.entries) e.key: walk(e.value, e.key)};
    }
    if (node is List<Object?>) {
      final items = [for (final item in node) walk(item, null)];
      if (key == 'types' || key == 'members') {
        random == null
            ? items.setAll(0, items.reversed.toList())
            : items.shuffle(random);
      }
      return items;
    }
    return node;
  }

  String write(Object? node) => switch (node) {
    final Map<String, Object?> m =>
      '{${[for (final e in m.entries) '${jsonEncode(e.key)}:${write(e.value)}'].join(',')}}',
    final List<Object?> l => '[${l.map(write).join(',')}]',
    final BigInt b => b.toString(),
    _ => jsonEncode(node),
  };

  return write(walk(parseLosslessJson(text), null));
}

/// The generated files of [text], keyed by name, in the order of the listing.
Map<String, String> generated(String text) =>
    generateCatalog(readCatalog(text), library: 'api');

/// What differs between two listings: the order of the names, and the files whose text differs.
List<String> differences(
  Map<String, String> expected,
  Map<String, String> actual,
) => [
  if (expected.keys.join(',') != actual.keys.join(',')) 'the listing differs',
  for (final name in expected.keys)
    if (expected[name] != actual[name]) 'the text of $name differs',
];

void main() {
  final long = '${'list<' * 13}string${'>' * 13}';
  final long2 = '${'list<' * 13}int32${'>' * 13}';
  final cases = <String, Future<String> Function()>{
    'the aliases of two types whose names meet': () async => catalogOf(
      [
        object('Ab', member('cD', long, 0)),
        object('AbC', member('d', long2, 0)),
      ].join(','),
    ),
    'the aliases of two members and a type that take the same name': () async =>
        catalogOf(
          [
            object('B', '${member('x', long, 0)},${member('xType', long2, 1)}'),
            object('BX', ''),
          ].join(','),
        ),
    'mini': () async => miniCatalog,
    'family (a union, its cases and abstract parents)': () async =>
        File('test/fixtures/catalogs/family.catalog.json').readAsStringSync(),
    'frozen (generics, closed uses, flags)': () async =>
        File('test/fixtures/catalogs/frozen.catalog.json').readAsStringSync(),
    'objects of the specification': () => readSpecFile('objects.catalog.json'),
    'rich of the specification': () => readSpecFile('rich.catalog.json'),
    'the duplex hub of the specification': () =>
        readSpecFile('duplex-hub.catalog.json'),
  };

  for (final entry in cases.entries) {
    test(
      '${entry.key}: the output is identical for every order of the arrays',
      () async {
        final text = await entry.value();
        final expected = generated(text);
        expect(
          differences(expected, generated(permuted(text, null))),
          isEmpty,
          reason: 'reversed',
        );
        for (var seed = 1; seed <= 4; seed++) {
          expect(
            differences(expected, generated(permuted(text, Random(seed)))),
            isEmpty,
            reason: 'shuffled, seed $seed',
          );
        }
      },
    );
  }
}
