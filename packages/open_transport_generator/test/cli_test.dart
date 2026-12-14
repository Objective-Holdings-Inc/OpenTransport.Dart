// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The command line and its config, in process: usage errors, a refused catalog, a second run that changes nothing, the
// `--check` flag, the removal of files of an earlier run, and the dependencies a project needs for `build_runner`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/mini_catalog.dart';

typedef Run = ({int code, String out, String err});

/// [path] with the separators of the platform written as `/`: the config tests name their paths as the spec does, and the
/// tool writes them with the separator of the platform it runs on.
String slashes(String path) => path.replaceAll(r'\', '/');

Future<Run> run(List<String> args) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runGenerator(args, out: out, err: err);
  return (code: code, out: out.toString(), err: err.toString());
}

void main() {
  late Directory work;

  setUp(() {
    work = Directory('test/e2e_work/cli')..createSync(recursive: true);
    addTearDown(() => work.deleteSync(recursive: true));
  });

  String write(String name, String text) {
    final file = File('${work.path}/$name')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    return file.path;
  }

  group('the config', () {
    GeneratorConfig parse(String text) =>
        GeneratorConfig.parse(text, directory: '/app');

    test('defaults: the output folder, the barrel named after it, build_runner on, closed uses come from the catalog', () {
      final config = parse('catalog: api/catalog.json');
      expect(slashes(config.catalogPath), '/app/api/catalog.json');
      expect(slashes(config.outputPath), '/app/lib/src/generated');
      expect(config.library, 'generated');
      expect(config.buildRunner, isTrue);
    });

    test('every key', () {
      final config = parse(
        'catalog: c.json\noutput: lib/api\nlibrary: my_api\nbuild_runner: false',
      );
      expect(slashes(config.outputPath), '/app/lib/api');
      expect(config.library, 'my_api');
      expect(config.buildRunner, isFalse);
    });

    test(
      'there is no wire option: an unknown key is an error that names it',
      () {
        for (final key in [
          'serializer',
          'naming',
          'date_format',
          'options',
          'format',
          'generic_uses',
        ]) {
          expect(
            () => parse('catalog: c.json\n$key: x'),
            throwsA(
              isA<FormatException>().having(
                (e) => e.message,
                'message',
                contains('unknown key "$key"'),
              ),
            ),
            reason: key,
          );
        }
      },
    );

    test('a missing catalog, a wrong type and a bad library name', () {
      expect(() => parse('output: lib'), throwsFormatException);
      expect(() => parse('catalog: 3'), throwsFormatException);
      expect(
        () => parse('catalog: c.json\nbuild_runner: yes please'),
        throwsFormatException,
      );
      expect(
        () => parse('catalog: c.json\nlibrary: MyApi'),
        throwsFormatException,
      );
      expect(() => parse('- a list'), throwsFormatException);
      expect(() => parse('catalog: [unclosed'), throwsFormatException);
    });
  });

  group('the command', () {
    test('--help prints the usage and exits 0', () async {
      final r = await run(['--help']);
      expect(r.code, 0);
      expect(r.out, allOf(contains('--config'), contains('--check')));
    });

    test('a missing config, an unknown option, an unknown key and a missing catalog exit 64', () async {
      expect((await run(['--config', '${work.path}/none.yaml'])).code, 64);
      expect((await run(['--wat'])).code, 64);
      final bad = write('bad.yaml', 'catalog: c.json\nserializer: json');
      final unknownKey = await run(['--config', bad]);
      expect(unknownKey.code, 64);
      expect(unknownKey.err, contains('unknown key "serializer"'));
      final noCatalog = write('nocatalog.yaml', 'catalog: missing.json');
      expect((await run(['--config', noCatalog])).code, 64);
    });

    test('a refused catalog exits 1 and prints every finding with its code and pointer', () async {
      write(
        'catalog.json',
        miniCatalog
            .replaceFirst('"radius"', '"class"')
            .replaceFirst('"side"', '"Side"'),
      );
      final config = write(
        'open_transport.yaml',
        'catalog: catalog.json\noutput: out\nbuild_runner: false',
      );
      final r = await run(['--config', config]);
      expect(r.code, 1);
      expect(
        r.err,
        allOf(
          contains('reserved-word /types/0/members/0/name'),
          contains('invalid-member-name /types/7/members/0/name'),
        ),
      );
      expect(
        Directory('${work.path}/out').existsSync(),
        isFalse,
        reason: 'nothing is written for a refused catalog',
      );
    });

    test('a path parameter kind no path can hold, beside a valid operation, exits 1 and writes nothing', () async {
      write(
        'catalog.json',
        catalogOf(
          object('Ack', ''),
          services:
              '[{"id":"demo","pattern":"v1","mount":"demo","hubs":[],"operations":['
              '{"name":"Get","pattern":"get/{id}","shape":"unary","method":"GET",'
              '"transports":["rest","websocket","webtransport"],'
              '"parameters":[{"name":"id","type":"uuid"}],'
              '"response":"Ack","problems":[]},'
              '{"name":"ByFlag","pattern":"flag/{flag}","shape":"unary","method":"GET",'
              '"transports":["rest","websocket","webtransport"],'
              '"parameters":[{"name":"flag","type":"bytes"}],'
              '"response":"Ack","problems":[]}]}]',
        ),
      );
      final config = write(
        'open_transport.yaml',
        'catalog: catalog.json\noutput: out\nbuild_runner: false',
      );
      final r = await run(['--config', config]);
      expect(r.code, 1);
      expect(
        r.err,
        contains(
          'invalid-parameter-type /services/0/operations/1/parameters/0/type',
        ),
      );
      expect(
        Directory('${work.path}/out').existsSync(),
        isFalse,
        reason: 'no client without the operation is written',
      );
    });

    test(
      'a second run changes nothing, --check agrees, and an edit is noticed',
      () async {
        write('catalog.json', miniCatalog);
        final config = write(
          'open_transport.yaml',
          'catalog: catalog.json\noutput: out\nlibrary: mini\nbuild_runner: false',
        );
        final first = await run(['--config', config]);
        expect(first.code, 0, reason: first.err);
        expect(
          first.out,
          allOf(
            contains('wrote 8 of 8 files'),
            contains('build_runner is off'),
          ),
        );
        final second = await run(['--config', config]);
        expect(second.out, contains('wrote 0 of 8 files'));
        expect((await run(['--config', config, '--check'])).code, 0);
        File('${work.path}/out/note.dart').writeAsStringSync('// edited\n');
        final check = await run(['--config', config, '--check']);
        expect(check.code, 1);
        expect(check.err, contains('out of date: note.dart'));
        final third = await run(['--config', config]);
        expect(third.out, contains('wrote 1 of 8 files'));
      },
    );

    test('a file of an earlier run for a type that is gone is removed, and a file that is not generated stays', () async {
      write('catalog.json', miniCatalog);
      final config = write(
        'open_transport.yaml',
        'catalog: catalog.json\noutput: out\nlibrary: mini\nbuild_runner: false',
      );
      await run(['--config', config]);
      write('catalog.json', miniCatalog.replaceFirst('"Color"', '"Colour"'));
      write('out/hand_written.dart', '// mine\n');
      write('out/color.mapper.dart', '// the part file of the old type\n');
      final r = await run(['--config', config]);
      expect(r.out, contains('1 removed'));
      expect(File('${work.path}/out/color.dart').existsSync(), isFalse);
      expect(File('${work.path}/out/color.mapper.dart').existsSync(), isFalse);
      expect(File('${work.path}/out/colour.dart').existsSync(), isTrue);
      expect(File('${work.path}/out/hand_written.dart').existsSync(), isTrue);
      write('out/old_type.dart', '$generatedMarker\n');
      expect(
        (await run(['--config', config, '--check'])).err,
        contains('stale: old_type.dart'),
      );
    });

    test('an unreadable config is a message and exit 64', () async {
      final unreadable = write('unreadable.yaml', 'catalog: c.json');
      await Process.run('chmod', ['000', unreadable]);
      addTearDown(() => Process.run('chmod', ['644', unreadable]));
      final result = await run(['--config', unreadable]);
      expect(result.code, 64);
      expect(result.err, contains('unreadable.yaml'));
    }, skip: _noChmod);

    test('a config that is not UTF-8 and a config that is a folder are messages and exit 64', () async {
      // A UTF-16 file, as a Windows editor saves one.
      final utf16 = File('${work.path}/utf16.yaml')
        ..writeAsBytesSync([0xff, 0xfe, 0x63, 0x00, 0x61, 0x00]);
      final notUtf8 = await run(['--config', utf16.path]);
      expect(notUtf8.code, 64);
      expect(notUtf8.err, contains('UTF-8'));
      Directory('${work.path}/folder.yaml').createSync();
      final folder = await run(['--config', '${work.path}/folder.yaml']);
      expect(folder.code, 64);
    });

    test('an unreadable catalog is a finding and exit 1', () async {
      final config = write(
        'open_transport.yaml',
        'catalog: catalog.json\noutput: out\nbuild_runner: false',
      );
      final catalog = File('${work.path}/catalog.json')
        ..writeAsStringSync(miniCatalog);
      await Process.run('chmod', ['000', catalog.path]);
      addTearDown(() => Process.run('chmod', ['644', catalog.path]));
      final result = await run(['--config', config]);
      expect(result.code, 1);
      expect(result.err, contains('catalog.json'));
    }, skip: _noChmod);

    test('a catalog that is a folder, not UTF-8 or too large is a finding and exit 1', () async {
      final config = write(
        'open_transport.yaml',
        'catalog: catalog.json\noutput: out\nbuild_runner: false',
      );
      final catalog = File('${work.path}/catalog.json')
        ..writeAsBytesSync([0x7b, 0xff, 0x7d]);
      final notUtf8 = await run(['--config', config]);
      expect(notUtf8.code, 1);
      expect(notUtf8.err, contains('schema'));
      catalog.deleteSync();
      Directory(catalog.path).createSync();
      final folder = await run(['--config', config]);
      expect(folder.code, 1);
      expect(folder.err, contains('not a file'));
      Directory(catalog.path).deleteSync();
      // A file of 17 MiB (sparse where the file system allows): the size is read from the file system, the file is
      // never read.
      catalog.openSync(mode: FileMode.write)
        ..truncateSync(17 * 1024 * 1024)
        ..closeSync();
      final tooLarge = await run(['--config', config]);
      expect(tooLarge.code, 1);
      expect(tooLarge.err, contains('catalog-too-large'));
    });

    test(
      'a symbolic link in the output folder is never written through',
      () async {
        write('catalog.json', miniCatalog);
        final config = write(
          'open_transport.yaml',
          'catalog: catalog.json\noutput: out\nbuild_runner: false',
        );
        final outside = File('${work.path}/outside.txt')
          ..writeAsStringSync('mine');
        Directory('${work.path}/out').createSync();
        Link('${work.path}/out/note.dart').createSync(outside.path);
        final r = await run(['--config', config]);
        expect(r.code, 1);
        expect(r.err, contains('symbolic link'));
        expect(outside.readAsStringSync(), 'mine');
        expect(
          [
            for (final e in Directory('${work.path}/out').listSync())
              p.basename(e.path),
          ],
          ['note.dart'],
          reason: 'the whole run is refused before the first file is written',
        );
      },
    );

    test('text of the config is escaped when it is printed', () async {
      final config = write(
        'weird.yaml',
        'catalog: c.json\nlibrary: "a\\e[31mb"',
      );
      final r = await run(['--config', config]);
      expect(r.code, 64);
      expect(r.err, isNot(contains('\u001b')));
      final key = write('weird2.yaml', 'catalog: c.json\n"x\\e[31m": 1');
      final k = await run(['--config', key]);
      expect(k.code, 64);
      expect(k.err, isNot(contains('\u001b')));
    });

    test(
      'a project without the packages the generated code needs is told which',
      () async {
        write(
          'pubspec.yaml',
          'name: nodeps\nenvironment:\n  sdk: ^3.14.0\ndependencies:\n  open_transport: ^0.1.0\n',
        );
        write('catalog.json', miniCatalog);
        final config = write(
          'open_transport.yaml',
          'catalog: catalog.json\noutput: lib/gen',
        );
        final r = await run(['--config', config]);
        expect(r.code, 1);
        expect(
          r.err,
          allOf(
            contains('build_runner'),
            contains('dart_mappable'),
            contains('dart_mappable_builder'),
            contains('uuid'),
          ),
        );
        expect(r.err, isNot(contains('open_transport,')));
        expect(
          Directory('${work.path}/lib/gen').existsSync(),
          isFalse,
          reason: 'nothing is written when build_runner cannot run afterwards',
        );
      },
    );
  });
}

/// `chmod 000` is how these tests make a file unreadable, and Windows has no `chmod`, so the two tests that need it are
/// not run there; the rest of the cases of each kind are.
final String? _noChmod = Platform.isWindows
    ? 'a file cannot be made unreadable with chmod on Windows'
    : null;
