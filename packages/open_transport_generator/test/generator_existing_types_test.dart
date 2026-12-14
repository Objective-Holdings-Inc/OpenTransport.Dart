// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The existing-types mode (`types_library`, issue 56): the generator writes the codecs, the clients and the barrel and
// refers to the classes of a library that already exists; it never writes a type declaration and never a `dart_mappable`
// part. The committed output of the fixture is the golden, written against the hand-written package `existing_contracts`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/mini_catalog.dart';

const String typesLibrary =
    'package:existing_contracts/existing_contracts.dart';

Catalog fixtureCatalog() => readCatalog(
  File('test/fixtures/catalogs/existing_types.catalog.json').readAsStringSync(),
);

void main() {
  group('the config key', () {
    GeneratorConfig parse(String text) =>
        GeneratorConfig.parse(text, directory: '/work');

    test('types_library is a package import; build_runner then defaults to off, because there is no part file', () {
      final config = parse('catalog: c.json\ntypes_library: $typesLibrary\n');
      expect(config.typesLibrary, typesLibrary);
      expect(config.buildRunner, isFalse);
      expect(parse('catalog: c.json\n').typesLibrary, isNull);
      expect(parse('catalog: c.json\n').buildRunner, isTrue);
    });

    test('build_runner: true beside types_library is refused: the mode writes no mapper part', () {
      expect(
        () => parse(
          'catalog: c.json\ntypes_library: $typesLibrary\nbuild_runner: true\n',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('build_runner'), contains('types_library')),
          ),
        ),
      );
      expect(
        parse(
          'catalog: c.json\ntypes_library: $typesLibrary\nbuild_runner: false\n',
        ).buildRunner,
        isFalse,
      );
    });

    test('the constructor holds the same rule for a config built by hand', () {
      expect(
        () => GeneratorConfig(
          directory: '/work',
          catalogPath: '/work/c.json',
          outputPath: '/work/out',
          library: 'api',
          buildRunner: true,
          typesLibrary: typesLibrary,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('anything that is not a package URI of a Dart library is refused', () {
      for (final bad in [
        '../dtos.dart',
        'dtos.dart',
        'dart:core',
        'file:///x/dtos.dart',
        'package:existing_contracts',
        'package:existing_contracts/dtos',
        'package:Existing/dtos.dart',
        'package:a/../b.dart',
        "package:a/b.dart';import 'dart:io",
        'package:a/b c.dart',
        '',
      ]) {
        expect(
          () => parse("catalog: c.json\ntypes_library: '$bad'\n"),
          throwsA(isA<FormatException>()),
          reason: bad,
        );
      }
    });
  });

  group('what is written', () {
    late Map<String, String> files;

    setUpAll(() {
      files = generateCatalog(
        fixtureCatalog(),
        library: 'existing_types',
        typesLibrary: typesLibrary,
      );
    });

    test('a codec per type, the hub client, the problem class and the barrel; no mapper hook', () {
      expect(files.keys.toList()..sort(), [
        'account_grant.dart',
        'account_index.dart',
        'account_rights.dart',
        'account_state.dart',
        'account_stream_message.dart',
        'account_summary.dart',
        'connector_kind.dart',
        'connectors_hub_client.dart',
        'existing_types.dart',
        'existing_types_problem.dart',
        'scope_mask.dart',
      ]);
    });

    test('no type declaration, no dart_mappable, no part file', () {
      final names = fixtureCatalog().types.map((t) => t.name);
      for (final e in files.entries) {
        for (final name in names) {
          expect(
            e.value,
            isNot(contains(RegExp('\\b(class|enum|typedef|type) $name\\b'))),
            reason: '${e.key} declares $name',
          );
        }
        expect(e.value, isNot(contains('dart_mappable')), reason: e.key);
        expect(e.value, isNot(contains('Mappable')), reason: e.key);
        expect(e.value, isNot(contains('SerializationRefused')), reason: e.key);
        expect(e.value, isNot(contains('part ')), reason: e.key);
      }
    });

    test('each file imports from the types library the type names it writes, and the codec files it calls', () {
      String flat(String name) => files[name]!.replaceAll(RegExp(r'\s+'), ' ');
      const lib = "import 'package:existing_contracts/existing_contracts.dart'";
      expect(flat('account_state.dart'), contains('$lib show AccountState;'));
      expect(
        flat('account_summary.dart'),
        contains('$lib show AccountSummary;'),
      );
      expect(
        flat('account_summary.dart'),
        contains("import 'account_state.dart';"),
      );
      expect(
        flat('account_summary.dart'),
        contains("import 'connector_kind.dart';"),
      );
      // The client names the enum and the flags type of a path parameter and calls the codecs of the others.
      final client = flat('connectors_hub_client.dart');
      expect(
        client,
        contains(
          '$lib show AccountGrant, AccountRights, AccountStreamMessage, AccountSummary, ConnectorKind;',
        ),
      );
      expect(client, contains("import 'account_grant.dart';"));
      expect(client, contains("import 'account_stream_message.dart';"));
      expect(client, contains("import 'account_summary.dart';"));
      expect(
        client,
        isNot(contains("import 'connector_kind.dart';")),
        reason: 'the path parameter uses the enum, not its codec',
      );
      expect(
        client,
        isNot(contains("import 'account_rights.dart';")),
        reason: 'the flags path parameter uses the getter bits, not its codec',
      );
      expect(client, contains('Int32SlotValue(rights.bits)'));
    });

    test('a codec builds a case with named arguments; a type with no member is built with const, so its constructor is const', () {
      final open = files['account_stream_message.dart']!;
      expect(open, contains('return const AccountOpen();'));
      expect(open, contains('return AccountConnect(kind: m0, label: m1);'));
      expect(open, contains('abstract final class AccountOpenCodec'));
      expect(open, contains('abstract final class AccountStreamMessageCodec'));
    });

    test('the committed fixture is what the generator writes now', () {
      final dir = Directory('test/fixtures/out/existing_types');
      for (final e in files.entries) {
        expect(
          File('${dir.path}/${e.key}').readAsStringSync(),
          e.value,
          reason:
              '${e.key}: run `dart run tool/regenerate_fixtures.dart` (test/fixtures/existing_types.yaml)',
        );
      }
      expect(
        dir
            .listSync()
            .whereType<File>()
            .map((f) => f.uri.pathSegments.last)
            .toList()
          ..sort(),
        files.keys.toList()..sort(),
      );
    });

    test('the output is the same on a second run', () {
      expect(
        generateCatalog(
          fixtureCatalog(),
          library: 'existing_types',
          typesLibrary: typesLibrary,
        ),
        files,
      );
    });

    test('the default mode is unchanged: types, mappers and the hook are still written', () {
      final own = generateCatalog(fixtureCatalog(), library: 'existing_types');
      expect(own.keys, contains('serialization_refused.dart'));
      expect(own['account_summary.dart'], contains('@MappableClass('));
      expect(
        own['account_summary.dart'],
        contains('final class AccountSummary'),
      );
    });
  });

  group('refusals', () {
    test('a flags type is generated: the codec builds the value with the public entry fromBits and reads bits, never the private constructor', () {
      final files = generateCatalog(
        readCatalog(miniCatalog),
        library: 'mini',
        typesLibrary: typesLibrary,
      );
      final text = files['rights.dart']!;
      expect(text, contains('Rights.fromBits(raw)'));
      expect(text, contains('value.bits'));
      expect(text, isNot(contains('._(')));
      expect(text, isNot(contains('._bits')));
      expect(text, isNot(contains('extension type')));
      // The writer reads the getter once per wire: the integer it judges is the integer it writes.
      expect(RegExp(r'value\.bits').allMatches(text), hasLength(2));
      expect(
        RegExp(r'checkFlags\(bits, _declared\)').allMatches(text),
        hasLength(2),
      );
      expect(text, contains('show Rights;'));
    });

    test('the flags codec is the same text in both modes: only the declaration differs', () {
      final own = generateCatalog(readCatalog(miniCatalog), library: 'mini');
      final existing = generateCatalog(
        readCatalog(miniCatalog),
        library: 'mini',
        typesLibrary: typesLibrary,
      );
      String codec(String text) =>
          text.substring(text.indexOf('/// The strict JSON'));
      expect(codec(existing['rights.dart']!), codec(own['rights.dart']!));
    });

    test('a catalog with a type and a client writes the codec and the client; nothing else', () {
      final files = generateCatalog(
        readCatalog(
          catalogOf(
            object('Ack', ''),
            services: sessionGetService('p', 'string'),
          ),
        ),
        library: 'api',
        typesLibrary: typesLibrary,
      );
      expect(files.keys.toList()..sort(), [
        'ack.dart',
        'api.dart',
        'api_problem.dart',
        'demo_client.dart',
      ]);
      expect(files['api.dart'], contains("export 'demo_client.dart';"));
    });
  });

  group('a template that no closed use names has no codec', () {
    test('its file is not written and no import lists no name', () {
      final files = generateCatalog(
        readCatalog(
          catalogOf(
            '${object('Ack', '')},{"name":"Box","entry":"object","parameters":["T"],"members":[{"name":"value","type":"T","position":0}]}',
            services: sessionGetService('p', 'string'),
          ),
        ),
        library: 'api',
        typesLibrary: typesLibrary,
      );
      expect(files.keys, isNot(contains('box.dart')));
      for (final e in files.entries) {
        expect(e.value, isNot(contains(' show ;')), reason: e.key);
      }
    });
  });

  group('the command', () {
    late Directory work;

    setUp(() {
      work = Directory('test/e2e_work/existing_cli')
        ..createSync(recursive: true);
      addTearDown(() => work.deleteSync(recursive: true));
    });

    test('writes the files, runs no build_runner, and --check finds them current', () async {
      File('${work.path}/catalog.json').writeAsStringSync(
        File('test/fixtures/catalogs/existing_types.catalog.json')
            .readAsStringSync(),
      );
      File('${work.path}/open_transport.yaml').writeAsStringSync(
        'catalog: catalog.json\noutput: out\nlibrary: existing_types\ntypes_library: $typesLibrary\n',
      );
      final out = StringBuffer();
      final err = StringBuffer();
      final first = await runGenerator(
        ['--config', '${work.path}/open_transport.yaml'],
        out: out,
        err: err,
      );
      expect(first, 0, reason: '$out$err');
      expect(out.toString(), contains('wrote 11 of 11 files'));
      expect(out.toString(), isNot(contains('build_runner')));
      expect(
        Directory('${work.path}/out').listSync().map((e) => e.path),
        isNot(contains(endsWith('.mapper.dart'))),
      );
      final check = StringBuffer();
      expect(
        await runGenerator(
          ['--config', '${work.path}/open_transport.yaml', '--check'],
          out: check,
          err: err,
        ),
        0,
        reason: '$check$err',
      );
      // A folder that moves from the default mode: the part file of a library that no longer declares it is stale.
      final orphan = File('${work.path}/out/account_summary.mapper.dart')
        ..writeAsStringSync('part of \'account_summary.dart\';\n');
      final stale = StringBuffer();
      expect(
        await runGenerator(
          ['--config', '${work.path}/open_transport.yaml', '--check'],
          out: check,
          err: stale,
        ),
        1,
      );
      expect(stale.toString(), contains('stale: account_summary.mapper.dart'));
      expect(
        await runGenerator(
          ['--config', '${work.path}/open_transport.yaml'],
          out: out,
          err: err,
        ),
        0,
        reason: '$out$err',
      );
      expect(orphan.existsSync(), isFalse);
      File('${work.path}/out/account_summary.dart').writeAsStringSync('x');
      expect(
        await runGenerator(
          ['--config', '${work.path}/open_transport.yaml', '--check'],
          out: check,
          err: err,
        ),
        1,
      );
    });
  });
}
