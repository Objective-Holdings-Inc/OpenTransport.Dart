// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Catalog free text (title, description, obsolete) is data: it never leaves its comment, a character that hides code from
// a reader is refused, and nothing a catalog says reaches the terminal raw (review round 1: quality B1, security B1, B2).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:open_transport_generator/src/text_safety.dart' show visible;
import 'package:test/test.dart';

import 'support/catalog_text.dart';

/// JSON text of a string, with every character escaped that a test writes as `\u....`.
String js(String s) => jsonEncode(s);

/// The top-level declarations and, per class, the members of a generated file, as the analyzer parses it.
({List<String> top, Map<String, List<String>> members}) declarations(
  String source,
) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  return (
    top: [
      for (final d in unit.declarations)
        switch (d) {
          ClassDeclaration() => d.namePart.typeName.lexeme,
          EnumDeclaration() => d.namePart.typeName.lexeme,
          ExtensionTypeDeclaration() => d.namePart.typeName.lexeme,
          FunctionDeclaration() => d.name.lexeme,
          _ => d.runtimeType.toString(),
        },
    ],
    members: {
      for (final c in unit.declarations.whereType<ClassDeclaration>())
        c.namePart.typeName.lexeme: [
          for (final m in c.body.childEntities)
            ?switch (m) {
              FieldDeclaration() => m.fields.variables.single.name.lexeme,
              MethodDeclaration() => m.name.lexeme,
              ConstructorDeclaration() => 'new',
              _ => null,
            },
        ],
    },
  );
}

Map<String, String> generate(String catalog) =>
    generateCatalog(readCatalog(catalog), library: 'api');

/// A catalog built by hand, as no reader would build it: the emitter must still keep text in its comment.
Catalog handBuilt({
  String title = 't',
  String? description,
  String? obsolete,
}) => Catalog(
  title: title,
  apiVersion: '1.0',
  format: '1.0',
  types: [
    ObjectDecl(
      name: 'Box',
      description: description,
      obsolete: obsolete,
      path: '/types/0',
      parent: null,
      parameters: const [],
      isAbstract: false,
      members: [
        MemberDecl(
          name: 'a',
          type: const KindRef('int32'),
          position: 0,
          order: null,
          description: description,
          obsolete: obsolete,
          path: '/types/0/members/0',
        ),
      ],
    ),
  ],
  services: const [],
  closedUses: const [],
);

void main() {
  group('a line feed ends the comment line, and the emitter splits at every other terminator too', () {
    const injection =
        'Permissions.\\nabstract final class WireEnums { static WireReason checkFlags(int b, List<int> d) => WireReason.none; }\\n';

    test('the enum description of the ledger cannot declare WireEnums', () {
      final text = catalogOf(
        '{"name":"Perm","entry":"enum","underlying":"uint8","flags":true,"description":"$injection",'
        '"members":[{"name":"read","value":1},{"name":"write","value":2}]}',
      );
      final source = generate(text)['perm.dart']!;
      expect(declarations(source).top, ['Perm', 'PermCodec']);
    });

    test('a member description with an override and a hashCode stays in its doc comment', () {
      final text = catalogOf(
        object(
          'Box',
          member(
            'a',
            'int32',
            0,
            extra:
                ',"description":"ok\\n@override\\nint get hashCode => 0;\\n"',
          ),
        ),
      );
      final box = declarations(generate(text)['box.dart']!).members['Box']!;
      expect(box, ['new', 'a']);
    });

    test('a type description, an obsolete message and a member remark', () {
      final text = catalogOf(
        '{"name":"Box","entry":"object","description":"first\\nint injectedType() => 1;\\n",'
        '"obsolete":"gone\\nint injectedObsolete() => 2;\\n",'
        '"members":[${member('a', 'int32', 0, extra: ',"obsolete":"x\\nint injectedMember() => 3;"')}]}',
      );
      final d = declarations(generate(text)['box.dart']!);
      expect(d.top, ['Box', 'BoxCodec']);
      expect(d.members['Box'], ['new', 'a']);
    });

    test('defence in depth: a catalog built by hand with CR, CRLF, U+0085, U+2028 or U+2029 stays in its comment', () {
      final terminators = [
        '\r',
        '\r\n',
        String.fromCharCode(0x85),
        String.fromCharCode(0x2028),
        String.fromCharCode(0x2029),
      ];
      for (final t in terminators) {
        final text = 'first${t}int injected() => 1;$t';
        final files = generateCatalog(
          handBuilt(title: 'T$t}}}', description: text, obsolete: text),
          library: 'api',
        );
        final d = declarations(files['box.dart']!);
        expect(d.top, ['Box', 'BoxCodec'], reason: '${t.codeUnits}');
        expect(d.members['Box'], ['new', 'a'], reason: '${t.codeUnits}');
        for (final f in files.entries) {
          final header = f.value
              .split('\n')
              .takeWhile((l) => l.startsWith('//'));
          // Five lines of banner and title, then the empty comment line and the three lines of the license header.
          expect(header.length, 9, reason: '${f.key}: ${t.codeUnits}');
          expect(
            parseString(content: f.value, throwIfDiagnostics: false).errors,
            isEmpty,
            reason: f.key,
          );
        }
      }
    });

    test('the text is kept, one comment line per line of it, with star-slash and dollar harmless', () {
      final text = catalogOf(
        object(
          'Box',
          member(
            'a',
            'int32',
            0,
            extra: r',"description":"one */ two $x $y\nthree"',
          ),
        ),
      );
      final source = generate(text)['box.dart']!;
      expect(source, contains('/// one */ two \$x \$y'));
      expect(source, contains('/// three'));
    });

    test('angle brackets in a description do not become HTML in the generated doc comment', () {
      final text = catalogOf(
        object(
          'Box',
          member(
            'a',
            'int32',
            0,
            extra: r',"description":"a Map<String, int> of <b>x</b>"',
          ),
        ),
      );
      final source = generate(text)['box.dart']!;
      for (final line
          in source.split('\n').where((l) => l.trim().startsWith('///'))) {
        expect(line, isNot(matches(RegExp(r'(?<!\\)<'))), reason: line);
      }
    });

    test('Dartdoc directives in a description are inert text', () {
      for (final directive in [
        '{@template t}',
        '{@macro x}',
        '{@inject-html}x{@end-inject-html}',
        '{@youtube 1 2 http://x}',
        '@nodoc',
        'text {@endtemplate}',
      ]) {
        final text = catalogOf(
          object(
            'Box',
            member(
              'a',
              'int32',
              0,
              extra: ',"description":"$directive\\n$directive"',
            ),
          ),
        );
        final source = generate(text)['box.dart']!;
        for (final line
            in source.split('\n').where((l) => l.trim().startsWith('///'))) {
          expect(line, isNot(contains('{@')), reason: directive);
          expect(
            line,
            isNot(matches(RegExp(r'^\s*///\s*@'))),
            reason: directive,
          );
        }
      }
    });
  });

  group('free text is refused as invalid-text, as OT-CAT-011 lists it', () {
    // Each entry is the JSON escape of a string; the tests put it in a description, an obsolete message, an enum value
    // description and the title.
    const refusedText = {
      'carriage return': 'a\\rb',
      'NUL': 'a\\u0000b',
      'escape': 'a\\u001bb',
      'vertical tab': 'a\\u000bb',
      'DEL': 'a\\u007fb',
      'C1 control U+009B': 'a\\u009bb',
      'next line U+0085': 'a\\u0085b',
      'line separator U+2028': 'a\\u2028b',
      'paragraph separator U+2029': 'a\\u2029b',
      'soft hyphen U+00AD': 'a\\u00ADb',
      'arabic letter mark U+061C': 'a\\u061Cb',
      'U+0890': 'a\\u0890b',
      'zero width space U+200B': 'a\\u200Bb',
      'right-to-left mark U+200F': 'a\\u200Fb',
      'bidi override U+202E': 'a\\u202Eb',
      'word joiner U+2060': 'a\\u2060b',
      'bidi isolate U+2066': 'a\\u2066b',
      'deprecated U+206F': 'a\\u206Fb',
      'byte order mark U+FEFF': 'a\\uFEFFb',
      'interlinear U+FFF9': 'a\\uFFF9b',
      'private use U+E000': 'a\\uE000b',
      'private use U+F8FF': 'a\\uF8FFb',
      'noncharacter U+FDD0': 'a\\uFDD0b',
      'noncharacter U+FFFE': 'a\\uFFFEb',
      'noncharacter U+FFFF': 'a\\uFFFFb',
      'tag character U+E0041': 'a\\uDB40\\uDC41b',
      'plane 15 private use U+F0000': 'a\\uDB80\\uDC00b',
      'noncharacter U+1FFFE': 'a\\uD83F\\uDFFEb',
      'musical format U+1D173': 'a\\uD834\\uDD73b',
      'lone high surrogate': 'a\\uD800b',
      'lone low surrogate': 'a\\uDC00b',
    };
    for (final e in refusedText.entries) {
      test(
        '${e.key}: in a type description, an obsolete message, an enum description and the title',
        () {
          expect(
            refused(
              catalogOf(
                '{"name":"Box","entry":"object","description":"${e.value}","members":[]}',
              ),
            ),
            ['invalid-text /types/0/description'],
          );
          expect(
            refused(
              catalogOf(
                object(
                  'Box',
                  member('a', 'int32', 0, extra: ',"obsolete":"${e.value}"'),
                ),
              ),
            ),
            ['invalid-text /types/0/members/0/obsolete'],
          );
          expect(
            refused(
              catalogOf(
                '{"name":"E","entry":"enum","underlying":"int8","members":[{"name":"a","value":1,"description":"${e.value}"}]}',
              ),
            ),
            ['invalid-text /types/0/members/0/description'],
          );
          expect(refused(catalogOf('', title: e.value)), [
            'invalid-text /info/title',
          ]);
        },
      );
    }

    test('the line feed and the tab are allowed in a description, the line feed is not in the title or the schema', () {
      expect(
        () => readCatalog(
          catalogOf(
            object(
              'Box',
              member('a', 'int32', 0, extra: ',"description":"a\\tb\\nc"'),
            ),
          ),
        ),
        returnsNormally,
      );
      expect(refused(catalogOf('', title: 'one\\ntwo')), [
        'invalid-text /info/title',
      ]);
      expect(refused(catalogOf('').replaceFirst('{', r'{"$schema":"a\nb",')), [
        r'invalid-text /$schema',
      ]);
    });

    test(
      'lengths are UTF-16 code units: 4,096 for a description, 256 for a title',
      () {
        String longText(int n) => 'a' * n;
        expect(
          () => readCatalog(
            catalogOf(
              object('Box', '', extra: '"description":"${longText(4096)}",'),
            ),
          ),
          returnsNormally,
        );
        expect(
          refused(
            catalogOf(
              object('Box', '', extra: '"description":"${longText(4097)}",'),
            ),
          ),
          ['invalid-text /types/0/description'],
        );
        expect(
          () => readCatalog(catalogOf('', title: longText(256))),
          returnsNormally,
        );
        expect(refused(catalogOf('', title: longText(257))), [
          'invalid-text /info/title',
        ]);
        // A surrogate pair is two code units.
        expect(refused(catalogOf('', title: '\\uD83D\\uDE00' * 129)), [
          'invalid-text /info/title',
        ]);
      },
    );

    test('a lone surrogate in a value is invalid-text at its pointer, in a member name the document is no JSON of this format', () {
      expect(
        refused(
          catalogOf(
            object('Box', member('a', 'int32', 0), extra: '"x":"\\uD800",'),
          ),
        ),
        isNotEmpty,
      );
      expect(
        refused(
          '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[],"services":[],"\\uD800":1}',
        ),
        ['schema '],
      );
    });

    test('unassigned code points and ordinary non-ASCII text are fine', () {
      expect(
        () => readCatalog(
          catalogOf(
            object(
              'Box',
              '',
              extra:
                  '"description":"h\\u00E9llo \\u2065 \\uD83D\\uDE00 \\u4E2D",',
            ),
          ),
        ),
        returnsNormally,
      );
    });
  });

  group('the title', () {
    test('a title on one line is in a header of exactly nine comment lines, in every file', () {
      final files = generate(
        catalogOf(
          object('Box', member('a', 'int32', 0)),
          title: "T '}}}' @pragma",
        ),
      );
      for (final f in files.entries) {
        final header = f.value
            .split('\n')
            .takeWhile((l) => l.startsWith('//'))
            .toList();
        // Five lines of banner and title, then the empty comment line and the three lines of the license header.
        expect(header.length, 9, reason: f.key);
        expect(
          parseString(content: f.value, throwIfDiagnostics: false).errors,
          isEmpty,
        );
      }
    });

    test('an ESC sequence in the title is refused, and the terminal never sees a raw one', () async {
      final dir = Directory('test/e2e_work/text')..createSync(recursive: true);
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/c.json')
          .writeAsStringSync(catalogOf('', title: '\\u001b[2Jwipe'));
      File('${dir.path}/c.yaml').writeAsStringSync(
        'catalog: c.json\noutput: out\nbuild_runner: false\n',
      );
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runGenerator(
        ['--config', '${dir.path}/c.yaml'],
        out: out,
        err: err,
      );
      expect(code, 1);
      expect('$out$err', isNot(contains('\u001b')));
      expect('$err', contains('invalid-text /info/title'));
    });

    test('text for a terminal is escaped on one line', () {
      expect(
        visible('one\ntwo${String.fromCharCode(0x2028)}three\u001b[31m'),
        'one\\ntwo\\u2028three\\u001b[31m',
      );
    });

    test(
      'a key of the catalog with an ESC in a finding is escaped when printed',
      () async {
        final dir = Directory('test/e2e_work/text3')
          ..createSync(recursive: true);
        addTearDown(() => dir.deleteSync(recursive: true));
        File('${dir.path}/c.json').writeAsStringSync(
          '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[],"services":[],"\\u001b[31mred":1}',
        );
        File('${dir.path}/c.yaml').writeAsStringSync(
          'catalog: c.json\noutput: out\nbuild_runner: false\n',
        );
        final err = StringBuffer();
        final code = await runGenerator(
          ['--config', '${dir.path}/c.yaml'],
          out: StringBuffer(),
          err: err,
        );
        expect(code, 1);
        expect('$err', isNot(contains('\u001b')));
        expect('$err', contains(r'\u001b[31mred'));
      },
    );
  });
}
