// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generator's tables against what they mirror: the runtime's own source (which writers can refuse, which names it
// exports) and the identifiers that the generated code and the `dart_mappable` part files actually use.
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:open_transport_generator/src/catalog_reader.dart'
    show catalogKinds, reservedTypeNames;
import 'package:open_transport_generator/src/dart_names.dart';
import 'package:open_transport_generator/src/wire_calls.dart';
import 'package:test/test.dart';

import 'support/spec_files.dart';

const String runtimeFolder = '../open_transport/lib';

void main() {
  test('the kinds that have a Dart type are the kinds of the catalog', () {
    expect(dartKindTypes.keys.toSet(), catalogKinds);
  });

  test('a type named Completer is refused: the generated clients use it', () {
    expect(
      () => readCatalog(
        '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[{"name":"Completer","entry":"object","members":[]}],"services":[]}',
      ),
      throwsA(
        isA<CatalogRefusal>().having(
          (e) => e.findings.any((f) => f.code == 'reserved-type-name'),
          'has reserved-type-name',
          isTrue,
        ),
      ),
    );
  });

  test(
    'refusingWriterKinds is what the runtime writers return, on both wires',
    () {
      for (final file in ['json_writer', 'message_pack_writer']) {
        final source = File('$runtimeFolder/src/serialization/$file.dart')
            .readAsStringSync();
        for (final kind in catalogKinds) {
          final method = 'write${kindMethodSuffix(kind)}';
          final signature = RegExp(
            '^  (WireReason|void) $method\\(',
            multiLine: true,
          ).firstMatch(source);
          expect(signature, isNotNull, reason: '$file has no $method');
          expect(
            signature!.group(1) == 'WireReason',
            writerRefuses(kind),
            reason: '$file.$method',
          );
        }
      }
      for (final file in ['json_reader', 'message_pack_reader']) {
        final source = File('$runtimeFolder/src/serialization/$file.dart')
            .readAsStringSync();
        for (final kind in catalogKinds) {
          final method = kind == 'json'
              ? 'readJsonValue'
              : 'read${kindMethodSuffix(kind)}';
          expect(
            source,
            contains(RegExp('\\b$method\\(')),
            reason: '$file has no $method',
          );
        }
      }
    },
  );

  test('every type that package:open_transport exports is a name a catalog type may not have', () {
    final source = File('$runtimeFolder/open_transport.dart')
        .readAsStringSync();
    final exported = {
      for (final m in RegExp(r'show\s+([^;]+);').allMatches(source))
        ...m
            .group(1)!
            .split(',')
            .map((n) => n.trim())
            .where((n) => RegExp(r'^[A-Z]').hasMatch(n)),
    };
    expect(exported.length, greaterThan(25));
    for (final name in exported) {
      var refused = true;
      try {
        readCatalog(
          '{"format":"1.0","info":{"title":"t","version":"1.0"},"types":[{"name":"$name","entry":"object","members":[]}],"services":[]}',
        );
        refused = false;
      } on CatalogRefusal catch (e) {
        refused = e.findings.any((f) => f.code == 'reserved-type-name');
      }
      expect(
        refused,
        isTrue,
        reason: '$name would hide the runtime inside a generated library',
      );
    }
  });

  test('every capitalised name in the generated code and in the mapper part files is declared, reserved or core', () async {
    final catalogNames = <String>{};
    final memberAliases = <String>{};
    final tokens = <String, String>{};
    for (final dir in ['objects', 'rich', 'family', 'frozen', 'desk']) {
      final catalog = readCatalog(
        dir == 'objects' || dir == 'rich'
            ? await readSpecFile('$dir.catalog.json')
            : File('test/fixtures/catalogs/$dir.catalog.json')
                  .readAsStringSync(),
      );
      catalogNames.addAll(catalog.types.map((t) => t.name));
      // A long member type is named by the public alias `<Type><Member>`.
      for (final t in catalog.types) {
        for (final m in switch (t) {
          ObjectDecl() => t.members,
          UnionDecl() => t.members,
          EnumDecl() => const <MemberDecl>[],
        }) {
          memberAliases.add('${t.name}${upperFirst(m.name)}');
        }
      }
      for (final f in Directory(
        'test/fixtures/out/$dir',
      ).listSync().whereType<File>()) {
        // Code only: comments (the catalog's descriptions are doc comments) and string literals are no identifiers.
        final source = f
            .readAsStringSync()
            .replaceAll(RegExp(r'//.*'), '')
            .replaceAll(RegExp(r"'[^'\n]*'"), "''");
        for (final m in RegExp(
          r'(?<![\$A-Za-z0-9_])[A-Z][A-Za-z0-9]*\b',
        ).allMatches(source)) {
          tokens.putIfAbsent(m.group(0)!, () => f.path);
        }
      }
    }
    final dartCore = {
      'Duration',
      'Float128',
      'Float16',
      'Float32',
      'Int128',
      'List',
      'Map',
      'Object',
      'String',
      'Uint128',
      'Uint64',
      'Uint8List',
      'UuidValue',
      'LocalDate',
      'LocalTime',
      'OffsetDateTime',
      'Decimal128',
      'Decimal32',
      'Decimal64',
      'JsonValue',
      'Never',
      'UnsupportedError',
      'Null',
      'Type',
      'Function',
      'Symbol',
      'Enum',
      'Iterable',
      'Set',
      'Exception',
      // The generator's text: the header, the docs, and the type parameters of a template.
      'GENERATED',
      'CODE',
      'DO',
      'NOT',
      'EDIT',
      'BY',
      'HAND',
      'MODIFY',
      'Generated',
      'API',
      'Change',
      'OpenTransport',
      'JSON',
      'MessagePack',
      'The',
      'Creates',
      'Wire',
      'Writes',
      'Reads',
      'Obsolete',
      'UTC',
      'T',
      'K',
      'V',
      'R',
      'U',
      'Out',
      'In',
      'Struct',
      'One',
      'Page',
      'Closed',
      'Flags',
      'Mask',
      'Edge',
      'Atlas',
      'OT',
      'DateTime',
    };
    final derived = RegExp(
      '^(${catalogNames.join('|')})(Codec|Mapper|Mappable|CopyWith|ValueCopy|Of[A-Za-z0-9]*)\$',
    );
    final clients = RegExp(
      r'(Client|HubClient|HubChannel|HubPush|Handle|Call|Problem)$',
    );
    final hubPush = RegExp(r'Hub[A-Z][A-Za-z0-9]+$');
    final unknown = {
      for (final e in tokens.entries)
        if (!catalogNames.contains(e.key) &&
            !derived.hasMatch(e.key) &&
            !clients.hasMatch(e.key) &&
            !hubPush.hasMatch(e.key) &&
            !memberAliases.contains(e.key) &&
            !dartCore.contains(e.key) &&
            !generatedLibraryNames.contains(e.key) &&
            !reservedTypeNames.contains(e.key) &&
            !e.key.startsWith(RegExp(r'\$|_')) &&
            !RegExp(r'^[A-Z]+$').hasMatch(e.key))
          e.key: e.value,
    };
    expect(
      unknown,
      isEmpty,
      reason:
          'names the generated code uses that the reserved list does not know: $unknown',
    );
  });

  test('snake case and first-letter helpers', () {
    expect(snakeCase('Flat5'), 'flat5');
    expect(snakeCase('SurveyOutput'), 'survey_output');
    expect(snakeCase('HTTPServer'), 'http_server');
    expect(snakeCase('Page'), 'page');
    expect(snakeCase('Int128Value'), 'int128_value');
    expect(lowerFirst('Read'), 'read');
    expect(upperFirst('aB'), 'AB');
  });
}
