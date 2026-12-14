// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Every input is a finding or a file, never a crash: huge numbers, long and deep expressions, names of core types as type
// parameters, positional arguments, nesting beyond the wire's depth limit, and output that would be unreasonably large
// (review round 1: security N1, N2, N3, N4, B3).
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:open_transport_generator/src/emitter.dart' show emitSources;
import 'package:open_transport_generator/src/generator.dart'
    show maxGeneratedBytes;
import 'package:test/test.dart';

import 'support/catalog_text.dart';

String nested(int depth, [String leaf = 'int32']) =>
    '${'list<' * depth}$leaf${'>' * depth}';

/// `Page<Page<...<Note>>>`, [depth] closed uses deep.
String generics(int depth) => '${'Page<' * depth}Note${'>' * depth}';

Map<String, String> generate(String text, {List<String> uses = const []}) =>
    generateCatalog(readCatalog(withClosedUses(text, uses)), library: 'api');

/// The number of the private alias that the public alias [name] stands for.
String _aliasOf(List<String> code, String name) {
  final line = code.firstWhere((l) => l.startsWith('typedef $name = _C'));
  return line.substring('typedef $name = _C'.length, line.length - 1);
}

/// The findings (`code pointer`) of the refusal that generating [text] throws.
List<String> generationRefused(String text, {List<String> uses = const []}) {
  try {
    generate(text, uses: uses);
  } on CatalogRefusal catch (e) {
    return [for (final f in e.findings) '${f.code} ${f.path}'];
  }
  fail('the catalog was generated');
}

void main() {
  group('numbers', () {
    test('a format with a number beyond any int is a finding, not a crash', () {
      final text = catalogOf('').replaceFirst(
        '"format":"1.0"',
        '"format":"99999999999999999999999999.0"',
      );
      expect(refused(text), ['unsupported-format /format']);
      expect(
        refused(
          catalogOf('').replaceFirst(
            '"format":"1.0"',
            '"format":"1.99999999999999999999999999"',
          ),
        ),
        ['unsupported-format /format'],
      );
    });

    test(
      'a position or a tag beyond an int is a schema finding at its pointer',
      () {
        expect(
          refused(
            catalogOf(
              object(
                'Box',
                member('a', 'int32', 0).replaceFirst(
                  '"position":0',
                  '"position":99999999999999999999',
                ),
              ),
            ),
          ),
          ['schema /types/0/members/0/position'],
        );
      },
    );
  });

  group('closedUses', () {
    final types =
        '${object('Note', '')},'
        '{"name":"Page","entry":"object","parameters":["T"],"members":[${member('items', 'list<T>', 0)}]}';

    test('an entry beyond 4,096 characters is a schema finding at its index, fast, with no stack overflow', () {
      final huge = 'Page<${'list<' * 200000}Note${'>' * 200000}>';
      final watch = Stopwatch()..start();
      expect(refused(catalogOf(types), uses: ['Page<Note>', huge]), [
        'schema /closedUses/1',
      ]);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test(
      'an entry with a character outside the grammar is a schema finding',
      () {
        expect(refused(catalogOf(types), uses: ['Page<Note>\u001b']), [
          'schema /closedUses/0',
        ]);
        expect(refused(catalogOf(types), uses: ['Page< Note>']), [
          'schema /closedUses/0',
        ]);
      },
    );

    test(
      'an entry nested beyond the wire depth is refused like a member type',
      () {
        expect(refused(catalogOf(types), uses: [generics(65)]), [
          'type-nesting-too-deep /closedUses/0',
        ]);
      },
    );
  });

  // OT-CAT-022 stops the closing of templates "for any input". The body of every template is closed on its own, so the
  // bound is on the whole catalog: the member visits of all closings share one budget, and the finite-value pass that
  // follows visits only what those closings and the declared types gave it.
  group('the work of closing the templates is bounded for the whole catalog', () {
    String templates(int count, String Function(int i) members) => [
      for (var i = 0; i < count; i++)
        '{"name":"X$i","entry":"object","parameters":["T"],"members":[${members(i)}]}',
    ].join(',');

    test('a mesh of templates that name each other with their own parameter is refused, not run for hours', () {
      // 50 templates, each with 50 list members of every template with its own parameter: regular, every closing is
      // under 512 uses, and 2,500 body uses close 50 uses of 50 members each.
      final text = catalogOf(
        templates(
          50,
          (i) => [
            for (var j = 0; j < 50; j++)
              member('m${j.toString().padLeft(2, '0')}', 'list<X$j<T>>', j),
          ].join(','),
        ),
      );
      final findings = refused(text);
      expect(findings, hasLength(1), reason: '$findings');
      expect(
        findings.single,
        startsWith('generic-instantiation-limit /types/'),
      );
    });

    test('templates that each reach a long chain with their own parameter are refused before the finite-value pass', () {
      // 100 chained templates F0..F99 and 1,100 templates that name F0 with their own parameter: each closes a chain of
      // 100 uses, 110,000 nodes in all, and `required` members keep every node on the finite-value pass.
      final chain = [
        for (var i = 0; i < 99; i++)
          '{"name":"F$i","entry":"object","parameters":["A"],"members":[${member('next', 'F${i + 1}<A>', 0)}]}',
        '{"name":"F99","entry":"object","parameters":["A"],"members":[${member('value', 'A', 0)}]}',
      ].join(',');
      final owners = [
        for (var k = 0; k < 1100; k++)
          '{"name":"Y$k","entry":"object","parameters":["P$k"],"members":[${member('first', 'F0<P$k>', 0)}]}',
      ].join(',');
      final findings = refused(catalogOf('$chain,$owners'));
      expect(findings, hasLength(1), reason: '$findings');
      expect(
        findings.single,
        startsWith('generic-instantiation-limit /types/'),
      );
    });
  });

  // One member visit of a closing is bounded by the size of the expression it would build, counted on the structure, not
  // by the visits alone. A timeout cannot interrupt the synchronous closing, so each test measures the time: the visits
  // that build the expressions take minutes for these catalogs, the refusal before the first one takes milliseconds.
  group('one visit of a closing is bounded by the size of what it would build', () {
    String tree(int depth, String leaf) => depth == 0
        ? leaf
        : 'P<${tree(depth - 1, leaf)},${tree(depth - 1, leaf)}>';
    String chain(int depth, String leaf) =>
        depth == 0 ? leaf : 'P<${chain(depth - 1, leaf)},K>';
    String members(int count, String type) => [
      for (var i = 0; i < count; i++)
        member('m${i.toString().padLeft(4, '0')}', type, i),
    ].join(',');
    const p =
        '{"name":"P","entry":"object","parameters":["A","B"],"members":[]}';

    List<String> refusedWithin(String text, List<String> uses) {
      final clock = Stopwatch()..start();
      final findings = refused(text, uses: uses);
      clock.stop();
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
      return findings;
    }

    test('a member that names its parameter 256 times, closed with an argument of 766 parts, is refused at once', () {
      final types = [
        object('K', ''),
        p,
        '{"name":"Big","entry":"object","parameters":["T"],"members":[${members(100, tree(8, 'T'))}]}',
      ].join(',');
      expect(refusedWithin(catalogOf(types), ['Big<${tree(8, 'K')}>']), [
        'generic-instantiation-limit /closedUses/0',
      ]);
    });

    test('a member that names its parameter 256 times, closed with a name of 3,000 characters, is refused at once', () {
      // 766 parts is under the parts limit, and the text is 256 x 3,000 characters.
      final names = [
        for (var i = 0; i < 300; i++)
          'L${i.toString().padLeft(3, '0')}${'a' * 2990}',
      ];
      final types = [
        for (final name in names) object(name, ''),
        p,
        '{"name":"Big","entry":"object","parameters":["T"],"members":[${members(100, tree(8, 'T'))}]}',
      ].join(',');
      final findings = refusedWithin(catalogOf(types), [
        for (final name in names) 'Big<$name>',
      ]);
      expect(findings, hasLength(300), reason: '${findings.take(3)}');
      expect(
        findings.every(
          (f) => f.startsWith('generic-instantiation-limit /closedUses/'),
        ),
        isTrue,
      );
    });

    test('the finite-value pass does not build the members of a use that the closing refused for its depth', () {
      // `T<X>` closes to `Q<P<..A..>, X>`, which nests 66 levels: refused for its depth alone, so it is not closed. The
      // finite-value pass reaches it as a needed type, and each of the members of `Q` would be 256 copies of `X`.
      final x = 'P<${chain(58, 'K')},${tree(7, 'K')}>';
      final types = [
        object('K', ''),
        p,
        '{"name":"Q","entry":"object","parameters":["C","B"],"members":[${members(600, tree(8, 'B'))}]}',
        '{"name":"T","entry":"object","parameters":["A"],"members":[${member('q', 'Q<${chain(5, 'A')},A>', 0)}]}',
        object('R', member('t', 'T<$x>', 0)),
      ].join(',');
      final findings = refusedWithin(catalogOf(types), const []);
      expect(findings, [
        'generic-instantiation-limit /types/4',
        'type-nesting-too-deep /types/4/members/0/type',
      ]);
    });
  });

  // The finite-value pass has a budget of its own work, as the closing has: after a refusal for depth alone the closing
  // stops, and the pass would go on through every distinct closed use that required members reach (4 members per level
  // over 10 levels: 4^10 of them, each nested 600 levels deep).
  test('the finite-value pass stops at its budget on a catalog whose closing was refused for depth', () {
    String wrap(String pattern, String inner) =>
        '${[for (final w in pattern.split('')) 'W$w<'].join()}$inner${'>' * pattern.length}';
    final patterns = [
      'a' * 59,
      'b' * 59,
      List.generate(59, (i) => i.isEven ? 'a' : 'b').join(),
      List.generate(59, (i) => i.isEven ? 'b' : 'a').join(),
    ];
    final types = [
      '{"name":"Wa","entry":"object","parameters":["T"],"members":[]}',
      '{"name":"Wb","entry":"object","parameters":["T"],"members":[]}',
      for (var level = 0; level < 10; level++)
        '{"name":"L$level","entry":"object","parameters":["A"],"members":[${[for (var i = 0; i < 4; i++) member('m$i', level == 9 ? 'int32' : 'L${level + 1}<${wrap(patterns[i], 'A')}>', i)].join(',')}]}',
    ].join(',');
    final clock = Stopwatch()..start();
    final findings = refused(catalogOf(types));
    clock.stop();
    expect(
      findings.where((f) => f.startsWith('generic-instantiation-limit ')),
      hasLength(1),
      reason: '$findings',
    );
    expect(clock.elapsed, lessThan(const Duration(seconds: 20)));
  });

  group('type parameters', () {
    for (final name in [
      'String',
      'List',
      'Map',
      'Set',
      'Object',
      'Duration',
      'Uint8List',
      'UuidValue',
      'JsonValue',
      'WireReason',
      'Field',
      'MappableClass',
      'Int128',
      'Decimal128',
      'LocalDate',
      'DateTime',
      'Never',
      'Null',
      'Iterable',
    ]) {
      test('a type parameter named $name is refused at its pointer', () {
        final text = catalogOf(
          '{"name":"Box","entry":"object","parameters":["$name"],"members":[${member('a', 'int32', 0)}]}',
        );
        expect(refused(text), [
          'reserved-type-parameter-name /types/0/parameters/0',
        ]);
      });
    }

    test('Function is a reserved word, the lower-case core types are no name at all', () {
      expect(
        refused(
          catalogOf(
            '{"name":"Box","entry":"object","parameters":["Function"],"members":[]}',
          ),
        ),
        ['reserved-type-parameter-name /types/0/parameters/0'],
      );
      for (final name in ['int', 'num', 'bool', 'dynamic', 'double', 'void']) {
        expect(
          refused(
            catalogOf(
              '{"name":"Box","entry":"object","parameters":["$name"],"members":[]}',
            ),
          ),
          ['invalid-name /types/0/parameters/0'],
          reason: name,
        );
      }
    });

    test('an ordinary parameter name is still fine', () {
      expect(
        () => readCatalog(
          catalogOf(
            '{"name":"Box","entry":"object","parameters":["Item"],"members":[${member('a', 'list<Item>', 0)}]}',
          ),
        ),
        returnsNormally,
      );
    });
  });

  group('nesting', () {
    String boxOf(int depth) =>
        catalogOf(object('Box', member('deep', nested(depth), 0)));

    for (final depth in [1, 16, 60, 64]) {
      test(
        'a member nested $depth levels deep is generated, in time and in bounded space',
        () {
          final watch = Stopwatch()..start();
          final files = generate(boxOf(depth));
          final size = files.values.fold<int>(0, (a, f) => a + f.length);
          // The output is quadratic at worst in the depth (one helper per level, each naming the whole type).
          expect(
            size,
            lessThan(20000 + 60 * depth * depth),
            reason: 'depth $depth gave $size characters',
          );
          expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
        },
      );
    }

    for (final depth in [65, 66, 200, 300, 680]) {
      test(
        'a member nested $depth levels deep is a type-nesting-too-deep finding, fast',
        () {
          final watch = Stopwatch()..start();
          expect(refused(boxOf(depth)), [
            'type-nesting-too-deep /types/0/members/0/type',
          ]);
          expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
        },
      );
    }

    test('nesting through maps, nullables and a closed generic counts the same way', () {
      final map = '${'map<' * 65}int32${'>' * 65}';
      expect(refused(catalogOf(object('Box', member('deep', map, 0)))), [
        'type-nesting-too-deep /types/0/members/0/type',
      ]);
      final mixed = '${'map<nullable<list<' * 22}int32${'>>>' * 22}';
      // 22 maps and 22 lists make 44 levels: below the limit, so it is generated; 33 of each are 66, refused.
      final mixedDeep = '${'map<nullable<list<' * 33}int32${'>>>' * 33}';
      expect(
        () => readCatalog(catalogOf(object('Box', member('deep', mixed, 0)))),
        returnsNormally,
      );
      expect(refused(catalogOf(object('Box', member('deep', mixedDeep, 0)))), [
        'type-nesting-too-deep /types/0/members/0/type',
      ]);
    });

    test('a template closed with a deep argument is refused at the use', () {
      final page =
          '{"name":"Page","entry":"object","parameters":["T"],"members":[${member('items', 'list<T>', 0)}]}';
      expect(
        refused(
          catalogOf(
            '$page,${object('Note', '')},${object('Box', member('deep', generics(65), 0))}',
          ),
        ),
        ['type-nesting-too-deep /types/2/members/0/type'],
      );
    });
  });

  group('total work', () {
    test('100 classes at the type-text limit are refused as soon as the output passes the cap, not after emitting them all', () {
      final catalog = readCatalog(
        withClosedUses(classesAtLimit(100), const []),
      );
      late CatalogRefusal refusal;
      try {
        generateCatalog(catalog, library: 'api');
        fail('the catalog was generated');
      } on CatalogRefusal catch (e) {
        refusal = e;
      }
      expect(refusal.findings.single.code, 'output-too-large');
      // The work done is bounded by the cap and one class (about 4 MB), not by the 100 classes (about 410 MB).
      final stopped = int.parse(
        RegExp(r'stopped after (\d+) bytes')
            .firstMatch(refusal.findings.single.message)!
            .group(1)!,
      );
      expect(stopped, greaterThan(maxGeneratedBytes));
      expect(stopped, lessThan(maxGeneratedBytes + 8 * 1024 * 1024));
    });

    test('a catalog whose classes together need more than the catalog budget of type text is refused before anything is emitted', () {
      // 200 classes of about 8,100 characters are 1.6 MiB of type text, more than the 1 MiB of a catalog.
      final findings = generationRefused(classesAtLimit(200));
      expect(findings, hasLength(1));
      expect(findings.single, matches(r'^catalog-too-complex /types/\d+$'));
    });
  });

  group('size', () {
    test('a catalog whose output would be unreasonably large is a finding, fast, not a crash or a hang', () {
      // Each class is below the type-text limit; together their source is more than the byte limit.
      final text = catalogOf(
        [
          for (var t = 0; t < 3; t++)
            object(
              'Box$t',
              [
                for (var i = 0; i < 20; i++)
                  member(
                    'm${i.toString().padLeft(3, '0')}',
                    distinctNested(64, t * 100003 + i * 7919 + 13),
                    i,
                  ),
              ].join(','),
            ),
        ].join(','),
      );
      final watch = Stopwatch()..start();
      expect(
        () => generate(text),
        throwsA(
          isA<CatalogRefusal>()
              .having((e) => e.findings.single.code, 'code', 'output-too-large')
              .having(
                (e) => e.findings.single.message,
                'message',
                contains('bytes'),
              ),
        ),
      );
      expect(watch.elapsed, lessThan(const Duration(minutes: 1)));
    });
  });

  group('type text', () {
    test('a class beyond the type-text limit is refused at its type, before anything is written, immediately', () {
      // 80 members of 64 levels are about 25,000 characters of type text, more than the 8,192 of the limit.
      final watch = Stopwatch()..start();
      expect(generationRefused(boxOfDeepMembers(80, 64)), [
        'class-too-complex /types/0',
      ]);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('the limit counts a template closed with long arguments and the member types of each use', () {
      final page =
          '{"name":"Page","entry":"object","parameters":["T"],"members":[${member('items', 'list<T>', 0)}]}';
      // 40 uses of 50 levels each: every use is distinct (its own leaf) and none implies another.
      final notes = [for (var k = 0; k < 40; k++) object('Note$k', '')];
      final text = catalogOf('$page,${notes.join(',')}');
      final uses = [
        for (var k = 0; k < 40; k++) '${'Page<' * 50}Note$k${'>' * 50}',
      ]..sort();
      expect(generationRefused(text, uses: uses), [
        'class-too-complex /types/0',
      ]);
    });

    test('a class below the limit is generated, and a long member type is written once, behind a public alias', () {
      final files = generate(boxOfDeepMembers(3, 64));
      final source = files['box.dart']!;
      final code = [
        for (final line in source.split('\n'))
          if (!line.trimLeft().startsWith('//')) line,
      ];
      // No line of code carries a long nested type: the field and the constructor name the alias of the member.
      expect(code.where((l) => l.length > 120), isEmpty);
      expect(
        code,
        contains('typedef BoxM000 = _C${_aliasOf(code, 'BoxM000')};'),
      );
      expect(code, contains('  final BoxM000 m000;'));
      expect(
        code.where((l) => l.startsWith('typedef _C')).length,
        greaterThan(64),
      );
    });

    test('the unformatted source of twenty distinct deep members stays within a fixed bound', () {
      // The bound the formatter's time relies on: generated bytes, not wall-clock time (the slow tag checks that).
      final bytes = emitSources(
        readCatalog(withClosedUses(boxOfDeepMembers(20, 64), const [])),
        library: 'api',
      ).values.fold<int>(0, (sum, text) => sum + text.length);
      expect(bytes, lessThan(maxGeneratedBytes ~/ 2));
    });
  });

  group('the command line', () {
    test('a positional argument is a usage error', () async {
      final err = StringBuffer();
      final code = await runGenerator(
        ['--config', 'x.yaml', 'run', 'build_runner'],
        out: StringBuffer(),
        err: err,
      );
      expect(code, 64);
      expect('$err', contains('run build_runner'));
    });

    test('a catalog that was a crash is a finding with exit 1', () async {
      final dir = Directory('test/e2e_work/limits')
        ..createSync(recursive: true);
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/c.yaml').writeAsStringSync(
        'catalog: c.json\noutput: out\nbuild_runner: false\n',
      );
      for (final (label, text) in [
        (
          'a huge format',
          catalogOf(
            '',
          ).replaceFirst('"format":"1.0"', '"format":"99999999999999999999.0"'),
        ),
        (
          'a deep member',
          catalogOf(object('Box', member('deep', nested(300), 0))),
        ),
        ('a title with a newline', catalogOf('', title: r'T\n}}}')),
      ]) {
        File('${dir.path}/c.json').writeAsStringSync(text);
        final err = StringBuffer();
        final code = await runGenerator(
          ['--config', '${dir.path}/c.yaml'],
          out: StringBuffer(),
          err: err,
        );
        expect(code, 1, reason: '$label: $err');
        expect('$err', isNot(contains('Unhandled')), reason: label);
      }
    });

    test('a file the generator cannot write is a message and exit 1, not a stack trace', () async {
      final dir = Directory('test/e2e_work/limits2')
        ..createSync(recursive: true);
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/c.json')
          .writeAsStringSync(catalogOf(object('Box', member('a', 'int32', 0))));
      File('${dir.path}/blocker')
          .writeAsStringSync('a file where the output folder should be');
      File('${dir.path}/c.yaml').writeAsStringSync(
        'catalog: c.json\noutput: blocker\nbuild_runner: false\n',
      );
      final err = StringBuffer();
      final code = await runGenerator(
        ['--config', '${dir.path}/c.yaml'],
        out: StringBuffer(),
        err: err,
      );
      expect(code, 1);
      expect('$err', contains('blocker'));
    });
  });
}
