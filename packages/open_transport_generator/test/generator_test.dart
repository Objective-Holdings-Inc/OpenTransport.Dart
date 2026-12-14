// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generator as a library: golden output for a small catalog, determinism, the guard tests of
// `generator-requirements.md` on the generated source, and every refusal path.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart' show withClosedUses;
import 'support/mini_catalog.dart';
import 'support/spec_files.dart';

/// `OT_UPDATE_GOLDEN=1 dart test test/generator_test.dart` rewrites the golden files.
final bool updateGolden = Platform.environment['OT_UPDATE_GOLDEN'] == '1';

Map<String, String> generate(String catalog, {String library = 'mini'}) =>
    generateCatalog(readCatalog(catalog), library: library);

/// What the generator says about a refused catalog: `code path` per finding.
List<String> refused(String catalog, {List<String> uses = const []}) {
  try {
    readCatalog(withClosedUses(catalog, uses));
  } on CatalogRefusal catch (e) {
    return [for (final f in e.findings) '${f.code} ${f.path}'];
  }
  fail('the catalog was accepted');
}

/// The catalog with one type replaced by [type] (a JSON object text), built from the mini catalog.
String withType(String type) {
  final catalog = jsonDecode(miniCatalog) as Map<String, Object?>;
  (catalog['types']! as List<Object?>).add(jsonDecode(type));
  return jsonEncode(catalog);
}

void main() {
  group('golden output', () {
    test('the files of the mini catalog are the golden files', () {
      final files = generate(miniCatalog);
      final dir = Directory('test/golden/mini');
      if (updateGolden) {
        dir.createSync(recursive: true);
        for (final e in files.entries) {
          File('${dir.path}/${e.key}.golden').writeAsStringSync(e.value);
        }
      }
      final golden = {
        for (final f in dir.listSync().whereType<File>())
          f.uri.pathSegments.last.replaceAll('.golden', ''): f
              .readAsStringSync(),
      };
      expect(
        files.keys.toList()..sort(),
        golden.keys.toList()..sort(),
        reason: 'the same set of files',
      );
      for (final e in files.entries) {
        expect(e.value, golden[e.key], reason: e.key);
      }
    });

    test('a second run is byte for byte the same, and a union and its cases are one file', () {
      final first = generate(miniCatalog);
      final second = generate(miniCatalog);
      expect(second.keys.toList(), first.keys.toList());
      for (final e in first.entries) {
        expect(second[e.key], e.value, reason: e.key);
      }
      expect(first.keys.toList(), [
        'color.dart',
        'library.dart',
        'note.dart',
        'page.dart',
        'rights.dart',
        'shape.dart',
        'serialization_refused.dart',
        'mini.dart',
      ]);
      expect(
        first['shape.dart'],
        allOf(
          contains('final class Circle extends Shape'),
          contains('final class Square extends Shape'),
        ),
      );
      expect(first['mini.dart'], contains("export 'shape.dart';"));
    });

    test('every file says it is generated, and carries nothing that changes between runs', () {
      for (final e in generate(miniCatalog).entries) {
        expect(e.value, startsWith(generatedMarker), reason: e.key);
        expect(e.value, contains('DO NOT EDIT'));
        expect(
          e.value,
          isNot(contains(RegExp(r'20\d\d-\d\d-\d\d'))),
          reason: 'no date: ${e.key}',
        );
      }
    });

    test('the output is what `dart format` writes', () async {
      final dir = Directory('test/e2e_work/format')
        ..createSync(recursive: true);
      addTearDown(() => dir.deleteSync(recursive: true));
      final files = generate(miniCatalog);
      for (final e in files.entries) {
        File('${dir.path}/${e.key}').writeAsStringSync(e.value);
      }
      final result = await Process.run(Platform.resolvedExecutable, [
        'format',
        '--set-exit-if-changed',
        dir.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });
  });

  group('the guards of generator-requirements.md', () {
    late Map<String, String> objects;
    late Map<String, String> rich;
    late Map<String, String> family;
    late Map<String, String> clientDefaults;
    late Map<String, String> duplexHub;
    late Catalog familyCatalog;
    late Catalog richCatalog;
    late Catalog objectsCatalog;
    late Catalog clientDefaultsCatalog;

    setUpAll(() async {
      objectsCatalog = readCatalog(await readSpecFile('objects.catalog.json'));
      richCatalog = readCatalog(await readSpecFile('rich.catalog.json'));
      objects = generateCatalog(objectsCatalog, library: 'objects');
      rich = generateCatalog(richCatalog, library: 'rich');
      familyCatalog = readCatalog(
        File('test/fixtures/catalogs/family.catalog.json').readAsStringSync(),
      );
      family = generateCatalog(familyCatalog, library: 'family');
      clientDefaultsCatalog = readCatalog(
        await readSpecFile('client-defaults.catalog.json'),
      );
      clientDefaults = generateCatalog(
        clientDefaultsCatalog,
        library: 'client_defaults',
      );
      duplexHub = generateCatalog(
        readCatalog(await readSpecFile('duplex-hub.catalog.json')),
        library: 'duplex_hub',
      );
    });

    /// The Dart type that a catalog type expression must have, written independently of the emitter.
    String expected(TypeRef t) => switch (t) {
      KindRef(:final kind) =>
        const {
              'uuid': 'UuidValue',
              'bytes': 'Uint8List',
              'string': 'String',
              'int32': 'int',
            }[kind] ??
            '*',
      ListRef(:final item) => 'List<${expected(item)}>',
      MapRef(:final value, :final uuidKey) =>
        'Map<${uuidKey ? 'UuidValue' : 'String'}, ${expected(value)}>',
      NullableRef(:final item) => '${expected(item)}?',
      DeclRef(:final name, :final args) =>
        args.isEmpty ? name : '$name<${args.map(expected).join(', ')}>',
      ParamRef(:final name) => name,
    };

    bool fits(String actual, String pattern) => RegExp(
      '^${RegExp.escape(pattern).replaceAll(r'\*', r'[A-Za-z0-9_]+')}\$',
    ).hasMatch(actual);

    void forEveryMember(
      Catalog catalog,
      Map<String, String> files,
      void Function(String file, MemberDecl m, String declared) check,
    ) {
      for (final type in catalog.types) {
        final members = switch (type) {
          ObjectDecl() => type.members,
          UnionDecl() => type.members,
          EnumDecl() => const <MemberDecl>[],
        };
        for (final m in members) {
          final source = files.values
              .where((s) => s.contains(RegExp('class ${type.name}(<| )')))
              .single;
          final unit = parseString(content: source).unit;
          final cls = unit.declarations
              .whereType<ClassDeclaration>()
              .singleWhere((c) => c.namePart.typeName.lexeme == type.name);
          final field = cls.body.childEntities
              .whereType<FieldDeclaration>()
              .expand((f) => f.fields.variables.map((v) => (f, v)))
              .singleWhere((e) => e.$2.name.lexeme == m.name);
          check(type.name, m, field.$1.fields.type!.toSource());
        }
      }
    }

    test('no uuid is a String: a member, a list element, a map key or value, a closed generic argument, a nullable', () {
      var uuidMembers = 0;
      for (final (catalog, files) in [
        (objectsCatalog, objects),
        (richCatalog, rich),
        (familyCatalog, family),
      ]) {
        forEveryMember(catalog, files, (type, m, declared) {
          if (m.type.toString().contains('uuid')) {
            uuidMembers++;
          }
          expect(
            fits(declared, expected(m.type)),
            isTrue,
            reason: '$type.${m.name}: $declared is not ${expected(m.type)}',
          );
        });
      }
      expect(uuidMembers, greaterThan(10));
    });

    test('every field is final, a hand-built collection is copied unmodifiable, and no member is a setter', () {
      var collections = 0;
      for (final source in [
        ...objects.values,
        ...rich.values,
        ...family.values,
        ...clientDefaults.values,
      ]) {
        final unit = parseString(content: source).unit;
        for (final cls in unit.declarations.whereType<ClassDeclaration>()) {
          final fields = cls.body.childEntities
              .whereType<FieldDeclaration>()
              .where((f) => !f.isStatic)
              .toList();
          for (final f in fields) {
            expect(
              f.fields.isFinal,
              isTrue,
              reason: '${cls.namePart.typeName.lexeme}: ${f.toSource()}',
            );
          }
          expect(
            cls.body.childEntities.whereType<MethodDeclaration>().where(
              (m) => m.isSetter,
            ),
            isEmpty,
          );
          final constructor = cls.body.childEntities
              .whereType<ConstructorDeclaration>()
              .singleOrNull;
          for (final f in fields) {
            final type = f.fields.type!.toSource();
            final isCollection =
                type.startsWith('List<') ||
                type.startsWith('Map<') ||
                type.startsWith('Uint8List');
            final name = f.fields.variables.single.name.lexeme;
            final initializer = constructor?.initializers
                .whereType<ConstructorFieldInitializer>()
                .where((i) => i.fieldName.name == name)
                .firstOrNull;
            if (isCollection) {
              collections++;
              final text = initializer?.expression.toSource() ?? '';
              expect(
                text,
                anyOf(
                  contains('.unmodifiable('),
                  contains('asUnmodifiableView()'),
                  startsWith('_freeze'),
                ),
                reason:
                    '${cls.namePart.typeName.lexeme}.$name is held as ${text.isEmpty ? 'a plain field' : text}',
              );
            }
          }
        }
      }
      expect(collections, greaterThan(20));
    });

    test('a DTO has no JSON, map or decode method of its own, and only copy, equals and stringify are generated', () {
      final forbidden = RegExp(
        r'\b(toMap|fromMap|toJson|fromJson|toJsonString|fromJsonString|decode|encode)\b',
      );
      for (final source in [
        ...objects.values,
        ...rich.values,
        ...family.values,
        ...clientDefaults.values,
      ]) {
        final unit = parseString(content: source).unit;
        if (source.contains("import 'package:open_transport/session.dart';")) {
          continue;
        }
        for (final cls in unit.declarations.whereType<ClassDeclaration>()) {
          final name = cls.namePart.typeName.lexeme;
          if (name.endsWith('Codec') || name == 'SerializationRefused') {
            continue;
          }
          for (final m
              in cls.body.childEntities.whereType<MethodDeclaration>()) {
            expect(
              m.name.lexeme,
              isNot(matches(forbidden)),
              reason: '$name.${m.name.lexeme}',
            );
          }
          for (final a in cls.metadata) {
            expect(
              a.toSource(),
              allOf(
                contains('hook: SerializationRefused()'),
                contains(
                  'generateMethods: GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify',
                ),
              ),
              reason: name,
            );
          }
          expect(cls.metadata.single.name.name, 'MappableClass');
        }
        expect(source, isNot(contains(RegExp(r'@MappableEnum|MappableValue'))));
      }
    });

    test('the part files that dart_mappable wrote have no toMap, fromMap, toJson or fromJson either', () {
      final mappers =
          [
                ...Directory('test/fixtures/out/objects').listSync(),
                ...Directory('test/fixtures/out/rich').listSync(),
                ...Directory('test/fixtures/out/client_defaults').listSync(),
              ]
              .whereType<File>()
              .where((f) => f.path.endsWith('.mapper.dart'))
              .toList();
      expect(mappers.length, greaterThan(20));
      for (final f in mappers) {
        expect(
          f.readAsStringSync(),
          isNot(
            contains(
              RegExp(
                r'\b(toMap|fromMap|toJson|fromJson|toJsonString|fromJsonString)\b',
              ),
            ),
          ),
          reason: f.path,
        );
      }
    });

    test('the committed fixtures are what the generator writes now', () {
      for (final (dir, files) in [
        ('objects', objects),
        ('rich', rich),
        ('family', family),
        ('client_defaults', clientDefaults),
        ('duplex_hub', duplexHub),
      ]) {
        for (final e in files.entries) {
          expect(
            File('test/fixtures/out/$dir/${e.key}').readAsStringSync(),
            e.value,
            reason:
                '$dir/${e.key}: run the generator on test/fixtures/$dir.yaml',
          );
        }
        final onDisk =
            Directory('test/fixtures/out/$dir')
                .listSync()
                .whereType<File>()
                .map((f) => f.uri.pathSegments.last)
                .where((n) => !n.endsWith('.mapper.dart'))
                .toList()
              ..sort();
        expect(onDisk, files.keys.toList()..sort());
      }
    });
  });

  group('Dartdoc directives in catalog text', () {
    test('the family fixture carries them in a description and they are inert in the committed output', () {
      final text = File('test/fixtures/out/family/animal.dart')
          .readAsStringSync();
      expect(text, contains('{&#64;template animals}'));
      expect(text, contains('/// &#64;nodoc'));
      expect(text, isNot(contains('{@')));
      expect(RegExp(r'^\s*///\s*@', multiLine: true).hasMatch(text), isFalse);
    });
  });
}
