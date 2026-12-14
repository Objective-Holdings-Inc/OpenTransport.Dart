// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The public alias of a long member type is `<Type><Member>` and must never be a name the generated file uses, a name of
// the catalog or a type parameter of its class: the inputs of review round 3 (NB-A), each of which once shadowed a name.
@TestOn('vm')
library;

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:open_transport_generator/src/catalog_reader.dart'
    show reservedTypeNames;
import 'package:open_transport_generator/src/dart_names.dart';
import 'package:open_transport_generator/src/wire_calls.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart';

/// `list` nested 13 times around `string`: 84 characters of Dart, so a member of it is named by an alias.
final String long = '${'list<' * 13}string${'>' * 13}';

Map<String, String> generate(String text) =>
    generateCatalog(readCatalog(text), library: 'api');

/// The public aliases (`typedef Name = _C<n>;`) of every generated file, by name.
Set<String> aliasesOf(Map<String, String> files) => {
  for (final text in files.values)
    for (final m in RegExp(
      r'^typedef ([A-Z]\w*) = ',
      multiLine: true,
    ).allMatches(text))
      m.group(1)!,
};

void main() {
  final reserved = {
    ...reservedTypeNames,
    ...generatedLibraryNames,
    ...dartCoreTypeNames,
    ...dartKindTypes.values,
  };

  final cases = <String, (String, String)>{
    'Uint8 {list, raw: bytes}': (
      object(
        'Uint8',
        '${member('list', long, 0)},${member('raw', 'bytes', 1)}',
      ),
      'Uint8ListType',
    ),
    'Local {date, when: date}': (
      object(
        'Local',
        '${member('date', long, 0)},${member('when', 'date', 1)}',
      ),
      'LocalDateType',
    ),
    'Mappable {field}': (
      object('Mappable', member('field', long, 0)),
      'MappableFieldType',
    ),
    'Offset {dateTime}': (
      object('Offset', member('dateTime', long, 0)),
      'OffsetDateTimeType',
    ),
    'Local {time}': (object('Local', member('time', long, 0)), 'LocalTimeType'),
    'Box<BoxItems> {items, v: BoxItems}': (
      '{"name":"Box","entry":"object","parameters":["BoxItems"],"members":['
          '${member('items', long, 0)},${member('v', 'BoxItems', 1)}]},'
          '${object('Use', member('b', 'Box<int32>', 0))}',
      'BoxItemsType',
    ),
  };

  for (final entry in cases.entries) {
    test(
      '${entry.key}: the alias is ${entry.value.$2}, not the name it would shadow',
      () {
        final text = catalogOf(entry.value.$1);
        final aliases = aliasesOf(generate(text));
        expect(aliases, contains(entry.value.$2));
        expect(aliases.intersection(reserved), isEmpty);
      },
    );
  }

  test('a name that is taken moves to the next one by a fixed rule: Type, Type2, Type3', () {
    // `Box.items` would be `BoxItems`; the catalog has that type, and `BoxItemsType`, and `BoxItemsType2`.
    final text = catalogOf(
      [
        object('Box', member('items', long, 0)),
        object('BoxItems', ''),
        object('BoxItemsType', ''),
        object('BoxItemsType2', ''),
      ].join(','),
    );
    final aliases = aliasesOf(generate(text));
    expect(aliases, {'BoxItemsType3'});
    expect(
      generate(text),
      generate(text),
      reason: 'the same catalog gives the same names',
    );
  });

  test('two classes whose aliases would be equal get different names, in catalog order', () {
    // `Ab` + `cD` and `AbC` + `d` are both `AbCD`.
    final text = catalogOf(
      [
        object('Ab', member('cD', long, 0)),
        object('AbC', member('d', long, 0)),
      ].join(','),
    );
    expect(aliasesOf(generate(text)), {'AbCD', 'AbCDType'});
  });

  test('a flags member named like a member the generated flags type defines is refused; none and all are the catalog\'s own', () {
    String flags(String name) => catalogOf(
      '{"name":"F","entry":"enum","underlying":"uint8","flags":true,"members":[{"name":"$name","value":${name == 'none' ? 0 : 1}}]}',
    );
    for (final name in [
      'bits',
      'isEmpty',
      'isNotEmpty',
      'contains',
      'containsAny',
      'without',
      'describe',
      'values',
      'fromBits',
    ]) {
      expect(refused(flags(name)), [
        'reserved-member-name /types/0/members/0/name',
      ], reason: name);
    }
    for (final name in ['none', 'all']) {
      expect(() => generate(flags(name)), returnsNormally, reason: name);
    }
    expect(aliasesOf(generate(flags('all'))), isEmpty);
    final text = generate(flags('all'))['f.dart']!;
    expect(RegExp('static const F all = ').allMatches(text), hasLength(1));
    expect(RegExp('static const F none = ').allMatches(text), hasLength(1));
  });

  test('the mask of fromBits is the OR of the declared values: a member of several bits adds all of them, a value of 0 none', () {
    final text = generate(
      catalogOf(
        '{"name":"F","entry":"enum","underlying":"uint8","flags":true,"members":[{"name":"a","value":1},{"name":"b","value":6},{"name":"c","value":8},{"name":"z","value":0}]}',
      ),
    )['f.dart']!;
    expect(text, contains('static const int _mask = 15;'));
    expect(text, contains('factory F.fromBits(int bits) {'));
    expect(text, contains('if (bits & ~_mask != 0) {'));
    expect(
      text,
      contains(RegExp(r'throw WireException\(\s*WireReason\.flagsMask,')),
    );
    expect(text, contains('return F._(bits);'));
  });

  test('the names do not depend on where a type or a member sits in its array (review round 4, NB-C)', () {
    final long2 = '${'list<' * 13}int32${'>' * 13}';
    final ab = object('Ab', member('cD', long, 0));
    final abC = object('AbC', member('d', long2, 0));
    for (final order in [
      [ab, abC],
      [abC, ab],
    ]) {
      final files = generate(catalogOf(order.join(',')));
      expect(files['ab.dart'], contains('typedef AbCD = '), reason: '$order');
      expect(files['ab_c.dart'], contains('typedef AbCDType = '));
    }
    final x = member('x', long, 0);
    final xType = member('xType', long2, 1);
    for (final members in ['$x,$xType', '$xType,$x']) {
      final files = generate(
        catalogOf('${object('B', members)},${object('BX', '')}'),
      );
      expect(aliasesOf(files), {'BXType', 'BXTypeType'}, reason: members);
      expect(files['b.dart'], contains('typedef BXType = _C'));
    }
  });

  test(
    'a type parameter of any class is a taken name: no alias spells one',
    () {
      final text = catalogOf(
        [
          object('Parent', member('items', long, 0), extra: '"abstract":true,'),
          '{"name":"Child","entry":"object","parent":"Parent","parameters":["ParentItems"],"members":[]}',
        ].join(','),
      );
      expect(aliasesOf(generate(text)), {'ParentItemsType'});
    },
  );

  test('a flags member called none or all keeps the meaning of the generated constant, or it is refused', () {
    String flags(String members) => catalogOf(
      '{"name":"F","entry":"enum","underlying":"uint8","flags":true,"members":[$members]}',
    );
    expect(
      refused(flags('{"name":"none","value":1},{"name":"read","value":2}')),
      ['flags-member-named-none-nonzero /types/0/members/0/value'],
    );
    expect(
      refused(flags('{"name":"all","value":1},{"name":"read","value":2}')),
      ['flags-member-named-all-partial /types/0/members/0/value'],
    );
    expect(
      () => readCatalog(
        flags(
          '{"name":"none","value":0},{"name":"read","value":2},{"name":"all","value":3}',
        ),
      ),
      returnsNormally,
    );
  });
}
