// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Every refusal path of the generator's catalog reader that is not a case of `refusals.json` (those are in
// `catalog_reader_test.dart`): the lossless integers, the Dart words, the derived names, the extra generic uses.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/mini_catalog.dart';

void main() {
  edgeCases();
  group('integers are read losslessly', () {
    test('64-bit enum values and the two values one double apart', () {
      final text = catalogOf(
        '''
{"name":"Edge","entry":"enum","underlying":"int64","members":[
  {"name":"below","value":9007199254740992},{"name":"above","value":9007199254740993}]},
{"name":"Mask64","entry":"enum","underlying":"uint64","flags":true,"members":[
  {"name":"high","value":9223372036854775808},{"name":"all","value":18446744073709551615}]}''',
      );
      final catalog = readCatalog(text);
      final edge = catalog.type('Edge')! as EnumDecl;
      expect(edge.values.map((v) => v.value), [
        BigInt.parse('9007199254740992'),
        BigInt.parse('9007199254740993'),
      ]);
      final mask = catalog.type('Mask64')! as EnumDecl;
      expect(mask.values.map((v) => v.value), [
        BigInt.parse('9223372036854775808'),
        BigInt.parse('18446744073709551615'),
      ]);
      final files = generateCatalog(catalog, library: 'api');
      // Up to 2^53 a decimal literal; above it two 32-bit halves, which dart2js accepts (it refuses a literal that a
      // JavaScript number cannot hold exactly) and the VM and dart2wasm wrap to the 64-bit pattern.
      expect(
        files['edge.dart'],
        allOf(contains('9007199254740992'), contains('0x200000 << 32 | 0x1')),
      );
      expect(
        files['mask64.dart'],
        allOf(
          contains('0x80000000 << 32 | 0x0'),
          contains('0xffffffff << 32 | 0xffffffff'),
          isNot(matches(RegExp(r'0x[0-9a-f]{14,}\b(?! <<)'))),
        ),
      );
    });

    test('the lossless parser keeps what jsonDecode loses', () {
      // jsonDecode turns the integer into a double: the digits are gone.
      expect(
        jsonDecode('18446744073709551615'),
        isA<double>().having(
          (d) => d.toString(),
          'text',
          isNot('18446744073709551615'),
        ),
      );
      expect(
        parseLosslessJson('18446744073709551615'),
        BigInt.parse('18446744073709551615'),
      );
      expect(parseLosslessJson('[9007199254740993]'), [
        BigInt.parse('9007199254740993'),
      ]);
    });

    test('a fraction, an exponent and -0 are no integer, a leading zero and a repeated key are no JSON', () {
      expect(parseLosslessJson('1.5'), isA<NonIntegerNumber>());
      expect(parseLosslessJson('1e3'), isA<NonIntegerNumber>());
      expect(parseLosslessJson('-0'), isA<NonIntegerNumber>());
      expect(() => parseLosslessJson('01'), throwsFormatException);
      expect(() => parseLosslessJson('{"a":1,"a":2}'), throwsFormatException);
      expect(() => parseLosslessJson('{"a":1,}'), throwsFormatException);
      expect(() => parseLosslessJson('[1] x'), throwsFormatException);
      expect(() => parseLosslessJson('"\\u12"'), throwsFormatException);
    });

    test('a value of text, a fraction or an out-of-range size is a schema fault at its pointer', () {
      const base =
          '{"name":"E","entry":"enum","underlying":"int8","members":[{"name":"a","value":VALUE}]}';
      expect(refused(catalogOf(base.replaceAll('VALUE', '"1"'))), [
        'schema /types/0/members/0/value',
      ]);
      expect(refused(catalogOf(base.replaceAll('VALUE', '1.0'))), [
        'schema /types/0/members/0/value',
      ]);
      expect(refused(catalogOf(base.replaceAll('VALUE', '128'))), [
        'enum-value-range /types/0/members/0/value',
      ]);
    });
  });

  group('the document', () {
    test('invalid UTF-8 and text that is not JSON are schema faults of the document', () {
      expect(
        () => readCatalogBytes(Uint8List.fromList([0x7b, 0xff, 0x7d])),
        throwsA(
          isA<CatalogRefusal>().having(
            (e) => e.findings.single.code,
            'code',
            'schema',
          ),
        ),
      );
      expect(refused('{'), ['schema ']);
      expect(refused('[]'), ['schema ']);
    });

    test('a catalog of another format is refused as unsupported', () {
      final other = miniCatalog.replaceFirst(
        '"format": "1.0"',
        '"format": "1.1"',
      );
      expect(refused(other), ['unsupported-format /format']);
      expect(
        refused(miniCatalog.replaceFirst('"format": "1.0"', '"format": "2.0"')),
        ['unsupported-format /format'],
      );
    });

    test('a dummy services array is refused as schema', () {
      expect(
        refused(catalogOf('', services: '[{"anything":true},{}]')),
        contains('schema /services/0'),
      );
    });

    test('an empty catalog generates only its barrel', () {
      expect(generateCatalog(readCatalog(catalogOf('')), library: 'api').keys, [
        'api.dart',
      ]);
    });
  });

  group('Dart words are refused where they would be an identifier', () {
    for (final word in [
      'class',
      'default',
      'in',
      'new',
      'is',
      'await',
      'yield',
      'void',
      'int',
      'double',
      'bool',
      'num',
      'dynamic',
    ]) {
      test('a member named $word', () {
        expect(refused(catalogOf(object('Box', member(word, 'int32', 0)))), [
          'reserved-word /types/0/members/0/name',
        ]);
      });
    }

    test(
      'an enum member whose lowered name is a word, and the type Function',
      () {
        expect(
          refused(
            catalogOf(
              '{"name":"E","entry":"enum","underlying":"int8","members":[{"name":"Class","value":1}]}',
            ),
          ),
          ['reserved-word /types/0/members/0/name'],
        );
        expect(refused(catalogOf(object('Function', ''))), [
          'reserved-word /types/0/name',
        ]);
      },
    );

    test('a built-in identifier such as get or as is a legal member name', () {
      final catalog = readCatalog(
        catalogOf(
          object(
            'Box',
            '${member('as', 'int32', 0)},${member('get', 'int32', 1)}',
          ),
        ),
      );
      final source = generateCatalog(catalog, library: 'api')['box.dart']!;
      expect(
        source,
        allOf(contains('final int as;'), contains('final int get;')),
      );
    });
  });

  test('a reserved word that reaches the emitter anyway fails loudly instead of being escaped', () {
    final catalog = Catalog(
      title: 't',
      apiVersion: '1.0',
      format: '1.0',
      types: const [
        ObjectDecl(
          name: 'Box',
          description: null,
          obsolete: null,
          path: '/types/0',
          parent: null,
          parameters: [],
          isAbstract: false,
          members: [
            MemberDecl(
              name: 'class',
              type: KindRef('int32'),
              position: 0,
              order: null,
              description: null,
              obsolete: null,
              path: '/types/0/members/0',
            ),
          ],
        ),
      ],
      services: const [],
      closedUses: const [],
    );
    expect(
      () => generateCatalog(catalog, library: 'api'),
      throwsA(
        isA<CatalogRefusal>()
            .having((e) => e.findings.single.code, 'code', 'generator-failure')
            .having(
              (e) => e.findings.single.message,
              'message',
              contains('"class"'),
            ),
      ),
    );
  });

  group('names that the generated code would declare twice', () {
    test('a type named like the codec of another', () {
      expect(
        refused(catalogOf('${object('Flat', '')},${object('FlatCodec', '')}')),
        ['generated-name-collision /types/1/name'],
      );
    });

    test('a type named like what dart_mappable builds for another', () {
      for (final suffix in ['Mapper', 'Mappable', 'CopyWith', 'ValueCopy']) {
        expect(
          refused(
            catalogOf('${object('Flat', '')},${object('Flat$suffix', '')}'),
          ),
          ['generated-name-collision /types/1/name'],
          reason: suffix,
        );
      }
    });

    test(
      'a type named like the runtime, dart_mappable or the catalog list',
      () {
        for (final name in [
          'WireReason',
          'JsonReader',
          'MapperContainer',
          'ClassMapperBase',
          'Field',
          'Then',
          'UuidValue',
          'MappableClass',
        ]) {
          expect(refused(catalogOf(object(name, ''))), [
            'reserved-type-name /types/0/name',
          ], reason: name);
        }
      },
    );
  });

  group('closedUses', () {
    final types =
        '${object('Note', member('text', 'string', 0))},'
        '{"name":"Page","entry":"object","parameters":["T"],"members":[${member('items', 'list<T>', 0)}]}';

    test('a closed use that no type names gets its codec', () {
      final catalog = readCatalog(
        withClosedUses(catalogOf('$types,${object('Other', '')}'), [
          'Page<Note>',
          'Page<Other>',
        ]),
      );
      expect(catalog.closedUses.map((u) => u.toString()), [
        'Page<Note>',
        'Page<Other>',
      ]);
      final source = generateCatalog(catalog, library: 'api')['page.dart']!;
      expect(
        source,
        allOf(
          contains('abstract final class PageOfNoteCodec'),
          contains('abstract final class PageOfOtherCodec'),
        ),
      );
    });

    test('an unknown type, a plain type and a wrong argument count are refused at /closedUses/i', () {
      expect(refused(catalogOf(types), uses: ['Missing<int32>']), [
        'unknown-type /closedUses/0',
      ]);
      expect(refused(catalogOf(types), uses: ['Note']), [
        'invalid-closed-use /closedUses/0',
      ]);
      expect(refused(catalogOf(types), uses: ['Page']), [
        'arity-mismatch /closedUses/0',
      ]);
      expect(refused(catalogOf(types), uses: ['Page<Note,Note>']), [
        'arity-mismatch /closedUses/0',
      ]);
      expect(refused(catalogOf(types), uses: ['Page<Note>', 'int32']), [
        'invalid-closed-use /closedUses/1',
      ]);
    });
  });

  group('the catalog is generated only when it is valid', () {
    test(
      'a refused catalog reports every finding, sorted by path and code',
      () {
        final text = catalogOf(
          object(
            'Box',
            '${member('class', 'Missing', 5)},${member('a', 'list<>', 0)}',
          ),
        );
        final findings = refused(text);
        expect(findings, [
          'reserved-word /types/0/members/0/name',
          'unknown-type /types/0/members/0/type',
          'invalid-type-expression /types/0/members/1/type',
        ]);
      },
    );
  });
}

void edgeCases() {
  group('names that only the emitter can see', () {
    final page =
        '{"name":"Page","entry":"object","parameters":["T"],"members":[${member('items', 'list<T>', 0)}]}';

    test('two closed uses whose codec names would be one, and a type named like a codec', () {
      // Pair<AAndB,C> and Pair<A,BAndC> both mangle to PairOfAAndBAndC.
      final pair =
          '{"name":"Pair","entry":"object","parameters":["K","V"],"members":[${member('first', 'K', 0)},${member('second', 'V', 1)}]}';
      final text = catalogOf(
        '${['A', 'AAndB', 'B', 'BAndC', 'C'].map((n) => object(n, '')).join(',')},$pair',
      );
      final catalog = readCatalog(
        withClosedUses(text, ['Pair<A,BAndC>', 'Pair<AAndB,C>']),
      );
      expect(
        () => generateCatalog(catalog, library: 'api'),
        throwsA(
          isA<CatalogRefusal>().having(
            (e) => e.findings.single.code,
            'code',
            'generated-name-collision',
          ),
        ),
      );
      final named = readCatalog(
        withClosedUses(
          catalogOf(
            '${object('PageOfNoteCodec', '')},${object('Note', '')},$page',
          ),
          ['Page<Note>'],
        ),
      );
      expect(
        () => generateCatalog(named, library: 'api'),
        throwsA(
          isA<CatalogRefusal>().having(
            (e) => e.findings.single.path,
            'path',
            '/types/2/name',
          ),
        ),
      );
    });

    test('a type whose file would be the barrel', () {
      expect(
        () => generateCatalog(
          readCatalog(catalogOf(object('Api', ''))),
          library: 'api',
        ),
        throwsA(
          isA<CatalogRefusal>().having(
            (e) => e.findings.single.path,
            'path',
            '/types/0/name',
          ),
        ),
      );
    });

    test('a closed generic takes no list, map or bytes as a type argument, wherever the use is written', () {
      final envelope =
          '{"name":"Envelope","entry":"object","parameters":["T"],"members":[${member('payload', 'T', 0)}]}';
      for (final argument in [
        'bytes',
        'list<int32>',
        'map<string>',
        'map<uuid,int32>',
        'nullable<list<int32>>',
        'nullable<bytes>',
      ]) {
        expect(
          refused(
            catalogOf(
              '$envelope,${object('Box', member('a', 'Envelope<$argument>', 0))}',
            ),
          ),
          ['generic-argument-is-collection /types/1/members/0/type'],
          reason: argument,
        );
        expect(refused(catalogOf(envelope), uses: ['Envelope<$argument>']), [
          'generic-argument-is-collection /closedUses/0',
        ], reason: argument);
      }
      expect(
        refused(
          catalogOf(
            '$envelope,{"name":"Holder","entry":"object","parent":"Envelope<list<int32>>","members":[]}',
          ),
        ),
        ['generic-argument-is-collection /types/1/parent'],
      );
      // Inside a template body the argument is written with the template's own parameter, and a list of it is a list.
      expect(
        refused(
          catalogOf(
            '$envelope,{"name":"Wrap","entry":"object","parameters":["T"],"members":[${member('inner', 'Envelope<list<T>>', 0)}]}',
          ),
        ),
        ['generic-argument-is-collection /types/1/members/0/type'],
      );
    });

    test('an object that holds a collection is a fine type argument, and a plain parameter too', () {
      final envelope =
          '{"name":"Envelope","entry":"object","parameters":["T"],"members":[${member('payload', 'T', 0)}]}';
      final catalog = readCatalog(
        catalogOf(
          '$envelope,${object('Inner', member('ids', 'list<uuid>', 0))},{"name":"Wrap","entry":"object","parameters":["T"],"members":[${member('inner', 'Envelope<T>', 0)}]},${object('Box', '${member('a', 'Envelope<Inner>', 0)},${member('b', 'Wrap<Inner>', 1)}')}',
        ),
      );
      expect(catalog.closedUses.map((u) => '$u'), [
        'Envelope<Inner>',
        'Wrap<Inner>',
      ]);
    });
  });
}
