// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-CAT-110: a `clientDefault` is a named constructor default on the generated DTO. The writer still writes the
// member; the reader still requires it. OT-CAT-111 (request-only) walks services.
@TestOn('vm')
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/spec_files.dart';

void main() {
  _refusalShapes();

  late Map<String, String> files;

  setUpAll(() async {
    files = generateCatalog(
      readCatalog(await readSpecFile('client-defaults.catalog.json')),
      library: 'client_defaults',
    );
  });

  test(
    'Draft named parameters carry the catalog constants and are not required',
    () {
      final source = files['draft.dart']!;
      expect(
        source,
        contains(
          'Creates a `Draft`; a member with a client default may be omitted.',
        ),
      );
      expect(source, contains('this.active = false'));
      expect(source, contains("this.blank = ''"));
      expect(source, contains('this.count = 4'));
      expect(source, contains('this.hue = Color.blue'));
      expect(source, contains("this.label = 'none'"));
      expect(source, contains('this.level = 7'));
      expect(
        source,
        contains("this.literal = 'say \"hi\" \\\\ \\\$ {x} café'"),
      );
      expect(source, contains('this.note,'));
      expect(source, contains('this.wide = const Int128.fromParts(0, 0)'));
      expect(source, isNot(contains('required this.active')));
      expect(source, isNot(contains('required this.literal')));
      expect(source, contains('final bool active;'));
      expect(source, contains('final String literal;'));
      expect(source, contains('final Int128 wide;'));
    },
  );

  test('a member without clientDefault stays required', () {
    expect(
      files['query.dart'],
      contains('const Query({required this.filter});'),
    );
    expect(files['survey.dart'], contains('required this.id'));
    expect(files['survey.dart'], contains('required this.title'));
    expect(files['choice.dart'], contains('required super.flag'));
  });

  test('every required parameter comes before every defaulted one (issue 28)', () {
    final catalog = readCatalog(
      catalogOf(
        '${object('Ack', '')},'
        '${object('Base', member('flag', 'boolean', 0, extra: ',"clientDefault":true'), extra: '"abstract":true,')},'
        '${object('Kid', '${member('count', 'int32', 1)},${member('extra', 'string', 2)},${member('note', 'string', 3, extra: ',"clientDefault":"n"')}', extra: '"parent":"Base",')}',
        services: requestService('Kid'),
      ),
    );
    final kid = generateCatalog(catalog, library: 'api')['kid.dart']!
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(', }', '}')
        .replaceAll('{ ', '{');
    expect(
      kid,
      contains(
        "const Kid({required this.count, required this.extra, super.flag = true, this.note = 'n'})",
      ),
    );
  });

  test('a child forwards an inherited clientDefault with super and a default', () {
    final catalog = readCatalog(
      catalogOf(
        '${object('Ack', '')},'
        '${object('Base', member('flag', 'boolean', 0, extra: ',"clientDefault":true'), extra: '"abstract":true,')},'
        '${object('Kid', '', extra: '"parent":"Base",')}',
        services: requestService('Kid'),
      ),
    );
    final files = generateCatalog(catalog, library: 'api');
    expect(files['base.dart'], contains('this.flag = true'));
    expect(files['kid.dart'], contains('super.flag = true'));
    expect(files['kid.dart'], isNot(contains('required super.flag')));
  });

  test('Filter and SurveyPatch emit the defaults; Ack has no members', () {
    expect(files['filter.dart'], contains('this.include = true'));
    expect(files['survey_patch.dart'], contains("this.note = 'keep'"));
    expect(files['ack.dart'], contains('const Ack();'));
  });

  test('the writer still names every Draft member, and the reader still requires them', () {
    final source = files['draft.dart']!;
    for (final name in [
      'active',
      'blank',
      'count',
      'hue',
      'label',
      'level',
      'literal',
      'note',
      'wide',
    ]) {
      expect(source, contains("w.writeMemberName('$name')"), reason: name);
      expect(source, contains("'$name'"), reason: name);
    }
    expect(source, contains('r.readMemberName(_names,'));
    expect(source, contains('if (!r.beginObject(9))'));
    expect(source, isNot(contains('clientDefault')));
  });

  test('a uint64 and int64 default above 2^53 is two 32-bit halves, a compile-time constant', () {
    final catalog = readCatalog(
      catalogOf(
        '${object('Ack', '')},'
        '${object('Wide', [member('big', 'int64', 0, extra: ',"clientDefault":9007199254740993'), member('high', 'uint64', 1, extra: ',"clientDefault":9223372036854775808'), member('lo', 'int128', 2, extra: ',"clientDefault":0'), member('uhi', 'uint128', 3, extra: ',"clientDefault":0')].join(','))}',
        services: requestService('Wide'),
      ),
    );
    final source = generateCatalog(catalog, library: 'api')['wide.dart']!;
    expect(source, contains('this.big = 0x200000 << 32 | 0x1'));
    expect(
      source,
      contains('this.high = const Uint64.fromBits(0x80000000 << 32 | 0x0)'),
    );
    expect(source, contains('this.lo = const Int128.fromParts(0, 0)'));
    expect(source, contains('this.uhi = const Uint128.fromParts(0, 0)'));
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    expect(unit.declarations.whereType<ClassDeclaration>(), isNotEmpty);
  });

  test('copyWith, equals and stringify stay the generated methods, and the field stays final', () {
    final source = files['draft.dart']!;
    expect(source, contains('GenerateMethods.copy'));
    expect(source, contains('GenerateMethods.equals'));
    expect(source, contains('GenerateMethods.stringify'));
    expect(source, contains('hook: SerializationRefused()'));
    final unit = parseString(content: source).unit;
    final draft = unit.declarations.whereType<ClassDeclaration>().firstWhere(
      (c) => c.namePart.typeName.lexeme == 'Draft',
    );
    for (final f in draft.body.childEntities.whereType<FieldDeclaration>()) {
      if (!f.isStatic) {
        expect(f.fields.isFinal, isTrue, reason: f.toSource());
      }
    }
  });
}

void _refusalShapes() {
  String draft(String type, String value) => catalogOf(
    '${object('Ack', '')},'
    '${object('Draft', member('x', type, 0, extra: ',"clientDefault":$value'))}',
    services: requestService('Draft'),
  );

  for (final number in ['1.5', '1e2', '-0']) {
    test(
      'a non-canonical number $number on an int32 clientDefault is schema only (issue 26)',
      () {
        expect(refused(draft('int32', number)), [
          'schema /types/1/members/0/clientDefault',
        ]);
      },
    );
  }

  test('string text on an ineligible slot is not judged: client-default-ineligible only (issue 27)', () {
    expect(refused(draft('uuid', r'"a\u0001b"')), [
      'client-default-ineligible /types/1/members/0/clientDefault',
    ]);
  });

  test('string text on a string slot is still judged (OT-CAT-011)', () {
    expect(refused(draft('string', r'"a\u0001b"')), [
      'invalid-text /types/1/members/0/clientDefault',
    ]);
  });
}
