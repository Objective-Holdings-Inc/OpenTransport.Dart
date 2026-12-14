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

  // OT-CAT-022: a template is judged as it is declared, and only a closed use is closed. A use inside a template that names
  // a type parameter is no closed use, so these catalogs close nothing, and a check does the work of the catalog and not of
  // the closings (there is no work budget).
  group('a template is not closed in its declared form (OT-CAT-022)', () {
    String templates(int count, String Function(int i) members) => [
      for (var i = 0; i < count; i++)
        '{"name":"X$i","entry":"object","parameters":["T"],"members":[${members(i)}]}',
    ].join(',');

    test('a mesh of templates that name each other with their own parameter is read at once', () {
      // 50 templates, each with 50 list members of every template with its own parameter: regular, and no closed use.
      final text = catalogOf(
        templates(
          50,
          (i) => [
            for (var j = 0; j < 50; j++)
              member('m${j.toString().padLeft(2, '0')}', 'list<X$j<T>>', j),
          ].join(','),
        ),
      );
      final clock = Stopwatch()..start();
      expect(readCatalog(text).types, hasLength(50));
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('templates that each reach a long chain with their own parameter are read at once', () {
      // 100 chained templates F0..F99 and 1,100 templates that name F0 with their own parameter.
      final chain = [
        for (var i = 0; i < 99; i++)
          '{"name":"F$i","entry":"object","parameters":["A"],"members":[${member('next', 'F${i + 1}<A>', 0)}]}',
        '{"name":"F99","entry":"object","parameters":["A"],"members":[${member('value', 'A', 0)}]}',
      ].join(',');
      final owners = [
        for (var k = 0; k < 1100; k++)
          '{"name":"Y$k","entry":"object","parameters":["P$k"],"members":[${member('first', 'F0<P$k>', 0)}]}',
      ].join(',');
      final clock = Stopwatch()..start();
      expect(readCatalog(catalogOf('$chain,$owners')).types, hasLength(1200));
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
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

    test('a member that names its parameter 256 times, closed with a name of 3,000 characters, is keyed by structure and refused once, at the use that spends the parts of the catalog', () {
      // Each closed use has 100 members of 511 parts, so the 1,048,576 parts of OT-CAT-022 are spent by the 21st use. The
      // text of a use is 256 x 3,000 characters and is never built.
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
      expect(findings, ['generic-instantiation-limit /closedUses/20']);
    });

    test('a use that the closing refused for its depth is refused for that alone, and nothing of it is built', () {
      // `T<X>` closes to `Q<P<..A..>, X>`, which nests 66 levels: refused for its depth alone, so it is not closed, and
      // the finite-value pass closes nothing at all.
      final x = 'P<${chain(58, 'K')},${tree(7, 'K')}>';
      final types = [
        object('K', ''),
        p,
        '{"name":"Q","entry":"object","parameters":["C","B"],"members":[${members(600, tree(8, 'B'))}]}',
        '{"name":"T","entry":"object","parameters":["A"],"members":[${member('q', 'Q<${chain(5, 'A')},A>', 0)}]}',
        object('R', member('t', 'T<$x>', 0)),
      ].join(',');
      final findings = refusedWithin(catalogOf(types), const []);
      expect(findings, ['type-nesting-too-deep /types/4/members/0/type']);
    });
  });

  // The finite-value pass has no budget (OT-CAT-023): it judges each type as it is declared and builds no closed use, so a
  // catalog of templates that nest each other 59 levels deep at 4 members per level over 10 levels is read at once.
  test('the finite-value pass builds no closed use, so a catalog of templates that nest deeply is read at once', () {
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
    expect(readCatalog(catalogOf(types)).types, hasLength(12));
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

  // Findings of the review of the alignment to the spec of OT-CAT-022 and OT-CAT-111: each of these catalogs was judged
  // wrongly, or took time or memory that the input does not earn.
  group('the closing of OT-CAT-022 and the walk of OT-CAT-111, as the spec says', () {
    String template(
      String name,
      List<String> parameters,
      String members, {
      bool abstract = false,
    }) =>
        '{"name":"$name","entry":"object",${abstract ? '"abstract":true,' : ''}"parameters":[${parameters.map((p) => '"$p"').join(',')}],"members":[$members]}';

    List<String> parameters(String prefix, int count) => [
      for (var i = 1; i <= count; i++) '$prefix$i',
    ];

    const kinds = [
      'boolean',
      'int16',
      'int32',
      'int64',
      'int8',
      'string',
      'uint16',
      'uint32',
      'uint64',
      'uint8',
    ];

    /// The [n]th use of a template of five parameters: every n is another use.
    String useOfFive(String name, int n) =>
        '$name<${[for (var d = 0, k = n; d < 5; d++, k ~/= 10) kinds[k % 10]].join(',')}>';

    test('a format of a million digits is judged as text, not parsed: unsupported-format, at once', () {
      final text = catalogOf('')
          .replaceFirst('"format":"1.0"', '"format":"1.${'1' * 1000000}"');
      expect(refused(text), ['unsupported-format /format']);
    }, timeout: const Timeout(Duration(seconds: 20)));

    test('a pattern of 8,193 code points is a schema finding alone: the shape of the services is judged before any rule of the types (OT-CAT-071)', () {
      final service = requestService('Note')
          .replaceFirst('"pattern":"send"', '"pattern":"${'a' * 8193}"');
      final text = catalogOf(
        [object('Ack', ''), object('Note', ''), object('Note', '')].join(','),
        services: service,
      );
      expect(refused(text), ['schema /services/0/operations/0/pattern']);
    });

    test('a closed use that two entries reach is closed once for the whole catalog: it is counted once, not once per entry', () {
      // C<int32> has 1,400 closed members of 401 parts: 561,400 parts. Reached by A<int32> and by B<int32>, counted twice
      // it would pass the 1,048,576 parts of the catalog, counted once it does not.
      final text = catalogOf(
        [
          object('Note', ''),
          template('M', parameters('P', 400), ''),
          template(
            'C',
            ['T'],
            [
              for (var i = 0; i < 1400; i++)
                member(
                  'm${i.toString().padLeft(4, '0')}',
                  'M<${List.filled(400, 'T').join(',')}>',
                  i,
                ),
            ].join(','),
          ),
          template('A', ['T'], member('c', 'C<T>', 0)),
          template('B', ['T'], member('c', 'C<T>', 0)),
        ].join(','),
      );
      final catalog = readCatalog(
        withClosedUses(text, const []).replaceFirst(
          '"services":[]',
          '"services":[],"closedUses":["A<int32>","B<int32>"]',
        ),
      );
      expect([
        for (final u in catalog.closedUses) '$u',
      ], containsAll(['A<int32>', 'B<int32>', 'C<int32>']));
    });

    test('the entries of closedUses count toward the 16,384 closed uses of the catalog, with the uses the types make', () {
      // 100 objects name 16,300 distinct closed uses; 200 entries add 200 more: the 16,385th is the 85th entry.
      final names = [for (var n = 0; n < 16300; n++) useOfFive('R', n)];
      final objects = [
        for (var o = 0; o < 100; o++)
          object(
            'Box${o.toString().padLeft(3, '0')}',
            [
              for (var m = 0; m < 163; m++)
                member(
                  'm${m.toString().padLeft(3, '0')}',
                  names[o * 163 + m],
                  m,
                ),
            ].join(','),
          ),
      ];
      final entries = [for (var n = 16300; n < 16500; n++) useOfFive('R', n)]
        ..sort();
      final text = catalogOf(
        [template('R', parameters('P', 5), ''), ...objects].join(','),
      );
      expect(refused(text, uses: entries), [
        'generic-instantiation-limit /closedUses/84',
      ]);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a map counts as one part, its key is no part: a closed member of 1,024 parts is within the limit, one of 1,025 is not', () {
      // R<A> has the member map<uuid,G<A, ... n times>>: the map, G and n arguments.
      String of(int arguments) => catalogOf(
        [
          object('Note', ''),
          template('G', parameters('P', arguments), ''),
          template(
            'R',
            ['A'],
            member(
              'g',
              'map<uuid,G<${List.filled(arguments, 'A').join(',')}>>',
              0,
            ),
          ),
          object('Box', member('r', 'R<Note>', 0)),
        ].join(','),
      );
      expect(readCatalog(of(1022)).closedUses, isNotEmpty);
      expect(refused(of(1023)), [
        'generic-instantiation-limit /types/3/members/0/type',
      ]);
    });

    test('an entry that another entry reaches is redundant, and of two that reach each other the later one is (OT-CAT-004)', () {
      final types = [
        object('Note', ''),
        template('A', ['T'], member('b', 'B<T>', 0)),
        template('B', ['T'], member('items', 'list<A<T>>', 0)),
        template('C', ['T'], member('items', 'list<T>', 0)),
        template('D', ['T'], member('c', 'C<T>', 0)),
      ].join(',');
      // A<Note> and B<Note> reach each other: the later is redundant. D<Note> reaches C<Note>, and C<Note> reaches nothing.
      expect(refused(catalogOf(types), uses: ['A<Note>', 'B<Note>']), [
        'redundant-closed-use /closedUses/1',
      ]);
      expect(refused(catalogOf(types), uses: ['C<Note>', 'D<Note>']), [
        'redundant-closed-use /closedUses/0',
      ]);
      expect(
        readCatalog(withClosedUses(catalogOf(types), ['A<Note>', 'D<Note>']))
            .closedUses,
        hasLength(4),
      );
    });

    test('an entry reaches the closed uses its arguments write: Pair<int32,int32> in Box<Pair<int32,int32>> makes the entry for Pair redundant', () {
      final types = [
        template('Box', ['T'], member('n', 'int32', 0)),
        template('Pair', [
          'A',
          'B',
        ], [member('first', 'A', 0), member('second', 'B', 1)].join(',')),
      ].join(',');
      expect(
        refused(
          catalogOf(types),
          uses: ['Box<Pair<int32,int32>>', 'Pair<int32,int32>'],
        ),
        ['redundant-closed-use /closedUses/1'],
      );
    });

    test('a template that one use of closing refused for its size reaches nothing for any use: its other entries make nothing redundant', () {
      final types = [
        object('A', ''),
        template('Inner', ['T'], ''),
        template('Box', ['T'], member('x', 'Inner<T>', 0)),
        template('Q', parameters('P', 250), ''),
        template('R', parameters('S', 4), ''),
      ].join(',');
      final big = 'Q<${List.filled(250, 'R<A,A,A,A>').join(',')}>';
      expect(
        refused(catalogOf(types), uses: ['Box<A>', 'Box<$big>', 'Inner<A>']),
        ['generic-instantiation-limit /closedUses/1'],
      );
    });

    test('a closed use that only a refused template reaches is not named by the catalog: its entry is not redundant for it', () {
      final types = [
        object('A', ''),
        template('Inner', ['T'], ''),
        template('Box', ['T'], member('x', 'Inner<T>', 0)),
        template('Q', parameters('P', 250), ''),
        template('R', parameters('S', 4), ''),
        object(
          'H',
          [
            member('a', 'Box<A>', 0),
            member(
              'b',
              'Box<Q<${List.filled(250, 'R<A,A,A,A>').join(',')}>>',
              1,
            ),
          ].join(','),
        ),
      ].join(',');
      expect(refused(catalogOf(types), uses: ['Inner<A>']), [
        'generic-instantiation-limit /types/5/members/1/type',
      ]);
    });

    test('the members of a type are closed before its parent: the limit is reported at the first member that passes it', () {
      // G<Note> and H<Note> each close to a member of 1,251 parts; the member of Box comes first.
      String big(String name, {bool abstract = false}) => template(
        name,
        ['T'],
        member('m', 'M<${List.filled(250, 'N<T,T,T,T>').join(',')}>', 0),
        abstract: abstract,
      );
      final text = catalogOf(
        [
          object('Note', ''),
          template('M', parameters('P', 250), ''),
          template('N', parameters('Q', 4), ''),
          big('G'),
          big('H', abstract: true),
          '{"name":"Box","entry":"object","parent":"H<Note>","members":[${member('g', 'G<Note>', 1)}]}',
        ].join(','),
      );
      expect(refused(text), [
        'generic-instantiation-limit /types/5/members/0/type',
      ]);
    });

    test('a request-only member with a clientDefault is request-only however many members its type has and however deep the types nest', () {
      // The walk has no count of steps and no depth of its own (OT-CAT-111): 8,200 members, and 70 types that name each other.
      final request = object(
        'Req',
        [
          member('flag', 'boolean', 0, extra: ',"clientDefault":true'),
          for (var i = 1; i <= 8200; i++)
            member('m${i.toString().padLeft(5, '0')}', 'int32', i),
          member('next', 'T1', 8201),
        ].join(','),
      );
      final chain = [
        for (var i = 1; i <= 70; i++)
          object('T$i', member('next', i == 70 ? 'int32' : 'T${i + 1}', 0)),
      ];
      final text = catalogOf(
        [object('Ack', ''), request, ...chain].join(','),
        services: requestService('Req'),
      );
      expect(readCatalog(text).types, isNotEmpty);
    });

    test('a limit that the walk does not reach is not a reason for a request-only clientDefault to be on a read', () {
      String big(String name) => template(name, [
        'T',
      ], member('m', 'M<${List.filled(250, 'N<T,T,T,T>').join(',')}>', 0));
      final text = catalogOf(
        [
          object('Ack', ''),
          object('Note', ''),
          template('M', parameters('P', 250), ''),
          template('N', parameters('Q', 4), ''),
          big('G'),
          object(
            'Req',
            member('flag', 'boolean', 0, extra: ',"clientDefault":true'),
          ),
          object('Unused', member('g', 'G<Note>', 0)),
        ].join(','),
        services: requestService('Req'),
      );
      expect(refused(text), [
        'generic-instantiation-limit /types/6/members/0/type',
      ]);
    });
  });
}
