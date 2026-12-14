// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The command line as a process, end to end: a config and a catalog in a folder inside the worktree, the CLI (which runs
// build_runner), the generated code compiled and used by a program, analysed with the repository's rules, and a second
// run that changes nothing, compared byte for byte.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/mini_catalog.dart';
import 'support/spec_files_io.dart';

const String program = r'''
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:uuid/uuid_value.dart';

import 'out/mini.dart';

void main() {
  final note = Note(
    author: UuidValue.fromString('00000000-0000-0000-0000-000000000001'),
    maybeScore: null,
    tags: ['a', 'b'],
    text: 'hello',
  );
  final library = Library(
    byId: {note.author: note},
    page: Page<Note>(items: [note], total: 1),
  );
  final json = JsonWriter();
  if (LibraryCodec.writeJson(json, library) != WireReason.none) {
    throw StateError('JSON write refused');
  }
  final pack = MessagePackWriter();
  if (LibraryCodec.writeMessagePack(pack, library) != WireReason.none) {
    throw StateError('MessagePack write refused');
  }
  final fromJson = LibraryCodec.readJson(JsonReader(json.toBytes()));
  final fromPack = LibraryCodec.readMessagePack(MessagePackReader(pack.toBytes()));
  if (fromJson != library || fromPack != library) {
    throw StateError('a round trip changed the value');
  }
  final Shape shape = Circle(name: 'c', radius: 3);
  final written = MessagePackWriter();
  ShapeCodec.writeMessagePack(written, shape);
  final back = ShapeCodec.readMessagePack(MessagePackReader(written.toBytes()));
  final label = switch (back!) {
    Circle(:final radius) => 'circle $radius',
    Square(:final side) => 'square $side',
  };
  final rights = Rights.read | Rights.write;
  print('ok $label ${note.copyWith(text: 'x').text} ${json.toText().length} ${rights.runtimeType}');
  try {
    note.tags.add('c');
    print('the list was mutable');
  } on UnsupportedError {
    print('immutable');
  }
  Uint8List(0);
}
''';

Map<String, List<int>> snapshot(Directory dir) => {
  for (final f in dir.listSync(recursive: true).whereType<File>())
    f.path: f.readAsBytesSync(),
};

void main() {
  late Directory work;

  setUp(() {
    work = Directory('test/e2e_work/app')..createSync(recursive: true);
    addTearDown(() => work.deleteSync(recursive: true));
  });

  Future<ProcessResult> dart(List<String> args) =>
      Process.run(Platform.resolvedExecutable, args);

  test('config, catalog, one command, build_runner, a program that uses the output, and a second run that changes nothing', () async {
    File('${work.path}/catalog.json').writeAsStringSync(miniCatalog);
    File(
      '${work.path}/open_transport.yaml',
    ).writeAsStringSync('catalog: catalog.json\noutput: out\nlibrary: mini\n');
    File('${work.path}/main.dart').writeAsStringSync(program);
    final config = '${work.path}/open_transport.yaml';

    final first = await dart(['run', 'bin/generate.dart', '--config', config]);
    expect(first.exitCode, 0, reason: '${first.stdout}${first.stderr}');
    expect(
      first.stdout,
      allOf(contains('wrote 8 of 8 files'), contains('build_runner finished')),
    );
    final out = Directory('${work.path}/out');
    expect(
      File('${out.path}/note.mapper.dart').existsSync(),
      isTrue,
      reason: 'build_runner wrote the part files',
    );
    expect(File('${out.path}/shape.mapper.dart').existsSync(), isTrue);

    final used = await dart(['run', '${work.path}/main.dart']);
    expect(used.exitCode, 0, reason: '${used.stdout}${used.stderr}');
    expect(
      used.stdout,
      allOf(contains('ok circle 3 x'), contains('immutable')),
    );

    final analysis = await dart(['analyze', '--fatal-infos', out.path]);
    expect(
      analysis.exitCode,
      0,
      reason: '${analysis.stdout}${analysis.stderr}',
    );

    final before = snapshot(out);
    final second = await dart(['run', 'bin/generate.dart', '--config', config]);
    expect(second.exitCode, 0, reason: '${second.stdout}${second.stderr}');
    expect(second.stdout, contains('wrote 0 of 8 files'));
    final after = snapshot(out);
    expect(after.keys.toList()..sort(), before.keys.toList()..sort());
    for (final entry in before.entries) {
      expect(
        after[entry.key],
        entry.value,
        reason: '${entry.key} changed on the second run',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('long member types whose aliases would shadow a name: generated, built, and analysed clean (review round 3, NB-A)', () async {
    final long = '${'list<' * 13}string${'>' * 13}';
    File('${work.path}/catalog.json').writeAsStringSync(
      catalogOf(
        [
          object(
            'Uint8',
            '${member('list', long, 0)},${member('raw', 'bytes', 1)}',
          ),
          object(
            'Local',
            '${member('date', long, 0)},${member('time', long, 1)},${member('when', 'date', 2)}',
          ),
          object('Mappable', member('field', long, 0)),
          object('Offset', member('dateTime', long, 0)),
          '{"name":"Box","entry":"object","parameters":["BoxItems"],"members":[${member('items', long, 0)},${member('v', 'BoxItems', 1)}]}',
          object('Use', member('b', 'Box<int32>', 0)),
        ].join(','),
      ),
    );
    File(
      '${work.path}/open_transport.yaml',
    ).writeAsStringSync('catalog: catalog.json\noutput: out\nlibrary: api\n');
    final run = await dart([
      'run',
      'bin/generate.dart',
      '--config',
      '${work.path}/open_transport.yaml',
    ]);
    expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    final analysis = await dart([
      'analyze',
      '--fatal-infos',
      '${work.path}/out',
    ]);
    expect(
      analysis.exitCode,
      0,
      reason: '${analysis.stdout}${analysis.stderr}',
    );
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('the duplex hub of the specification: one command, build_runner, analysed clean, a second run that changes nothing', () async {
    File('${work.path}/open_transport.yaml').writeAsStringSync(
      'catalog: ${specRoot().absolute.path}/conformance/catalog/duplex-hub.catalog.json\n'
      'output: out\n'
      'library: duplex_hub\n',
    );
    final config = '${work.path}/open_transport.yaml';
    final first = await dart(['run', 'bin/generate.dart', '--config', config]);
    expect(first.exitCode, 0, reason: '${first.stdout}${first.stderr}');
    expect(
      first.stdout,
      allOf(contains('wrote 8 of 8 files'), contains('build_runner finished')),
    );
    final out = Directory('${work.path}/out');
    expect(File('${out.path}/connectors_hub_client.dart').existsSync(), isTrue);
    expect(
      File('${out.path}/account_stream_message.mapper.dart').existsSync(),
      isTrue,
      reason: 'build_runner wrote the part files',
    );
    final analysis = await dart(['analyze', '--fatal-infos', out.path]);
    expect(
      analysis.exitCode,
      0,
      reason: '${analysis.stdout}${analysis.stderr}',
    );

    final before = snapshot(out);
    final second = await dart(['run', 'bin/generate.dart', '--config', config]);
    expect(second.exitCode, 0, reason: '${second.stdout}${second.stderr}');
    expect(second.stdout, contains('wrote 0 of 8 files'));
    expect(snapshot(out), before);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
