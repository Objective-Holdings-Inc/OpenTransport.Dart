// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Typed session clients from catalog `services`: golden files per call shape, REST-only
// operations omitted, empty OPEN parameter lists are `const`, and a second run is identical.
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

/// `OT_UPDATE_GOLDEN=1 dart test test/generator_clients_test.dart` rewrites the golden files.
final bool updateGolden = Platform.environment['OT_UPDATE_GOLDEN'] == '1';

Map<String, String> deskFiles() => generateCatalog(
  readCatalog(
    File('test/fixtures/catalogs/desk.catalog.json').readAsStringSync(),
  ),
  library: 'desk',
);

void main() {
  late Map<String, String> files;

  setUpAll(() {
    files = deskFiles();
  });

  test('the client files of the desk catalog are the golden files', () {
    const names = [
      'boards_hub_client.dart',
      'desk_client.dart',
      'desk_problem.dart',
      'items_hub_client.dart',
    ];
    final dir = Directory('test/golden/desk');
    if (updateGolden) {
      dir.createSync(recursive: true);
      for (final name in names) {
        File('${dir.path}/$name.golden').writeAsStringSync(files[name]!);
      }
    }
    expect(files.keys, containsAll(names));
    for (final name in names) {
      expect(
        files[name],
        File('${dir.path}/$name.golden').readAsStringSync(),
        reason: name,
      );
    }
  });

  test(
    'a generated file never takes, builds or reads an address (issue 31)',
    () {
      // A generated client wraps a connected `SessionClient`; the address was injected when that
      // session was opened (`BaseAddress`, `connectNativeSession`, `connectBrowserSession`).
      final address = RegExp(
        r'\bUri\b|[a-z][a-z0-9+.-]*://|dart:io|dart:html|fromEnvironment|\bPlatform\b|OT_BASE_ADDRESS',
      );
      for (final e in files.entries) {
        expect(address.hasMatch(e.value), isFalse, reason: e.key);
      }
    },
  );

  test('a second run is byte for byte the same', () {
    final second = deskFiles();
    expect(second.keys.toList(), files.keys.toList());
    for (final e in files.entries) {
      expect(second[e.key], e.value, reason: e.key);
    }
  });

  test('unary, server-stream, client-stream, duplex, push, record and REST-only omission', () {
    final items = files['items_hub_client.dart']!;
    final boards = files['boards_hub_client.dart']!;
    final desk = files['desk_client.dart']!;
    expect(items, contains('Future<Item> get(UuidValue id) async'));
    expect(
      items,
      contains('Stream<Tick> watch(UuidValue id, Empty request) async*'),
    );
    expect(items, contains('Future<Tick> upload(Stream<Tick> request) async'));
    expect(items, contains('Future<ChatCall> chat(UuidValue id) async'));
    expect(
      items,
      contains('Future<ItemsHubChannel> openClientChannel() async'),
    );
    expect(items, contains('sealed class ItemsHubPush'));
    expect(items, contains('final class ItemsHubNotify extends ItemsHubPush'));
    expect(boards, contains('Future<ItemHandle> open({UuidValue? id}) async'));
    expect(boards, contains('final class ItemHandle'));
    expect(boards, contains('Stream<Item> get changes'));
    expect(boards, contains('Future<void> edit(ItemPatch patch)'));
    expect(boards, contains('Future<void> dispose() async'));
    expect(boards, isNot(contains('openClientChannel')));
    expect(boards, isNot(contains('BoardsHubChannel')));
    expect(boards, contains('final DuplexStream _stream'));
    expect(desk, contains('Future<JsonValue> echo(JsonValue request) async'));
    expect(desk, isNot(contains('ping')));
    expect(desk, contains("const Open('v1/echo', [])"));
    expect(items, contains("const Open('v1/items', [])"));
    expect(items, contains("const Open('v1/items/upload', [])"));
    expect(
      files['desk_problem.dart'],
      contains('final class DeskProblem implements Exception'),
    );
  });

  test('the generated desk clients analyse clean', () async {
    final r = await Process.run(Platform.resolvedExecutable, [
      'analyze',
      '--fatal-infos',
      'test/fixtures/out/desk',
    ]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
