// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Issue 31: OpenTransport never chooses a host or a port. The address is injected (`Uri`,
/// `OT_BASE_ADDRESS`, `OpenTransport:BaseAddress`; see `BaseAddress`). This test reads every Dart,
/// Markdown, YAML and JSON file of the packages (library code, tools, generated fixtures and goldens,
/// docs, tests) and fails on a `localhost` name, a loopback or wildcard address, `InternetAddress.loopback`
/// or `.any`, or a fixed port. Port 0 (the system picks) is the only port literal. A test double uses a
/// placeholder host such as `example.test`; a server in a test reports the port it was bound to.
///
/// This is a tripwire, not a guarantee: it reads text, so string concatenation, a hex or decimal
/// address, or a host assembled at run time defeats it. The behaviour is proven by the tests of
/// `BaseAddress` and of the connectors; this test catches the careless literal.
///
/// Rust sources are not scanned: `native/src/session.rs` resolves a caller-supplied `localhost` or
/// `*.localhost` name to loopback on Windows (a given host, not a default) and its unit tests parse
/// literals.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Files that may name a forbidden token, each with the reason and the kinds it may name (null:
/// every kind). Add an entry only for a documented placeholder; a new reason is a review question.
const Map<String, ({String reason, Set<String>? kinds})> _allowed = {
  'packages/open_transport/test/no_default_address_test.dart': (
    reason: 'the samples of the scanner itself',
    kinds: null,
  ),
  'packages/open_transport/lib/src/session/base_address.dart': (
    reason: 'the rule that `ws` is accepted only for a loopback host names `localhost` and `127.0.0.0/8`',
    kinds: {'a localhost name', 'an IPv4 loopback or wildcard address'},
  ),
  'packages/open_transport/test/uri_value_test.dart': (
    reason: 'the samples of the `uri` grammar: a text with a port is a text of the grammar (OT-WIRE-420), and a port in a sample is the proof that a default port is kept, never an address this library uses',
    kinds: {'a fixed port in a URL'},
  ),
  'packages/open_transport/test/session/base_address_test.dart': (
    reason: 'the samples of the loopback rule: ws to a loopback host, and ws to hosts that only look like one',
    kinds: {
      'a localhost name',
      'an IPv4 loopback or wildcard address',
      'an IPv6 loopback or wildcard address',
    },
  ),
};

final Map<String, RegExp> _forbidden = {
  'a localhost name': RegExp(r'localhost', caseSensitive: false),
  'an IPv4 loopback or wildcard address': RegExp(
    r'(?<![\d.])(127(\.\d{1,3}){3}|0\.0\.0\.0)(?![\d.])',
  ),
  'an IPv6 loopback or wildcard address': RegExp(r'\[::1?\]'),
  'InternetAddress.loopback or .any': RegExp(
    r'InternetAddress\s*\.\s*(loopback|any)',
  ),
  // The authority: optional userinfo, then a bracketed IPv6 literal (its colons are not a port) or a
  // host with no colon, then the port.
  'a fixed port in a URL': RegExp(
    r'://(?:[^\s/'
    "'"
    r'"`<>@]*@)?(?:\[[^\]\s]*\]|[^\s/'
    "'"
    r'"`<>\[\]:]*):(?!0+(?!\d))\d+',
  ),
  'a fixed port assignment': RegExp(
    r'\bport\s*[:=]\s*(?!0+(?!\d))\d+',
    caseSensitive: false,
  ),
};

/// The names of the forbidden tokens found in [text].
List<String> defaultAddressFindings(String text) => [
  for (final entry in _forbidden.entries)
    if (entry.value.hasMatch(text)) entry.key,
];

void main() {
  group('the scanner', () {
    test('finds every default host and fixed port form', () {
      const samples = {
        'a localhost name': ['https://localhost/hub', 'api.LOCALHOST'],
        'an IPv4 loopback or wildcard address': [
          'https://127.0.0.1/hub',
          "'0.0.0.0'",
        ],
        'an IPv6 loopback or wildcard address': ['https://[::1]/hub', '[::]'],
        'InternetAddress.loopback or .any': [
          'InternetAddress.loopbackIPv4',
          'InternetAddress.any',
        ],
        'a fixed port in a URL': [
          'https://example.test:4433/hub',
          'wss://example.test:443',
          'https://[2001:db8::1]:4433/hub',
          'https://user@example.test:4433/hub',
        ],
        'a fixed port assignment': ['port: 4433', 'port = 8080', 'port: 01'],
      };
      for (final entry in samples.entries) {
        for (final sample in entry.value) {
          expect(
            defaultAddressFindings(sample),
            contains(entry.key),
            reason: sample,
          );
        }
      }
    });

    test('lets a placeholder host, an injected value and port 0 pass', () {
      const samples = [
        'https://example.test/hub',
        'https://example.test:0/hub',
        'https://example.test:00/hub',
        'https://user:secret@example.test/',
        'https://<host>:<port>/<mount>',
        'port: 0',
        'idleMs: 30000',
        'Uri.parse(Platform.environment[name]!)',
        '10.99.0.99',
        'https://[2001:db8::1]/hub',
        'https://[2001:db8::1]:0/hub',
      ];
      for (final sample in samples) {
        expect(defaultAddressFindings(sample), isEmpty, reason: sample);
      }
    });
  });

  test(
    'no package, fixture, golden or doc carries a default host or a fixed port',
    () {
      final root = _workspaceRoot();
      final problems = <String>[];
      var scanned = 0;
      for (final file in _files(root)) {
        final relative = _relativeKey(root, file);
        // An allowed file may name only the kinds of its entry; null allows every kind.
        final allowed = _allowed[relative];
        if (allowed != null && allowed.kinds == null) {
          continue;
        }
        scanned++;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          for (final finding in defaultAddressFindings(lines[i])) {
            if (allowed != null && allowed.kinds!.contains(finding)) {
              continue;
            }
            problems.add('$relative:${i + 1}: $finding: ${lines[i].trim()}');
          }
        }
      }
      expect(scanned, greaterThan(100), reason: 'the scan found too few files');
      expect(problems, isEmpty, reason: problems.join('\n'));
    },
  );
}

Directory _workspaceRoot() {
  var directory = Directory.current.absolute;
  while (!File(
    p.join(directory.path, 'packages', 'open_transport', 'pubspec.yaml'),
  ).existsSync()) {
    final parent = directory.parent;
    if (parent.path == directory.path) {
      fail(
        'the workspace root (the folder that holds packages/) was not found',
      );
    }
    directory = parent;
  }
  return directory;
}

/// The files of the packages and of the root documents the scan covers.
Iterable<File> _files(Directory root) sync* {
  const extensions = ['.dart', '.md', '.yaml', '.json'];
  const skipped = ['.dart_tool', 'target', '.git'];
  for (final entity in root.listSync(followLinks: false)) {
    if (entity is File && entity.path.endsWith('.md')) {
      yield entity;
    }
  }
  for (final base in ['packages', 'docs']) {
    final directory = Directory(p.join(root.path, base));
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) {
        continue;
      }
      final relative = _relativeKey(root, entity);
      // `tool/embed_vectors.dart` stages a git-ignored copy of the spec's files for the browser run: they are the
      // spec's texts, not this repository's, and a vector file names ports and hosts as data.
      if (relative.contains('/test/generated/spec/') ||
          relative.split('/').any(skipped.contains) ||
          !extensions.any(relative.endsWith)) {
        continue;
      }
      yield entity;
    }
  }
}

/// The path of [file] below [root] with `/` between the segments on every platform, the form of the keys
/// of `_allowed` and of the reported findings.
String _relativeKey(Directory root, File file) =>
    p.posix.joinAll(p.split(p.relative(file.path, from: root.path)));
