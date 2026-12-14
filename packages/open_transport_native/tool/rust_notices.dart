// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Writes `native/THIRD-PARTY-NOTICES.txt`: the licences of the Rust crates that `native/Cargo.lock` locks into the
/// normal (non-development) dependency tree of the native library, for every target.
///
/// The list is `cargo tree -e normal --target all` and the licence expression of each crate is the `license` field of its
/// `Cargo.toml` in `cargo metadata`. The licence texts are the licence, copying, notice and copyright files found in each
/// crate's own package (the top level and every folder below it), copied unchanged (a CRLF line end is written as LF) and
/// attributed to the crates and files they come from; no text is written here. The file is plain text, not Markdown: the
/// texts keep their own tabs and line shapes. The crates are read from the local cargo registry, so `cargo fetch --locked`
/// has to have run.
///
/// ```text
/// cd packages/open_transport_native
/// dart run tool/rust_notices.dart           # writes native/THIRD-PARTY-NOTICES.txt
/// dart run tool/rust_notices.dart --check   # exit 1 when the file is not what Cargo.lock gives
/// ```
library;

import 'dart:convert';
import 'dart:io';

const String _output = 'native/THIRD-PARTY-NOTICES.txt';

/// The name of a licence, notice or copying file: `LICENSE`, `LICENSE-MIT`, `LICENCE.md`, `COPYING`, `NOTICE`,
/// `UNLICENSE`, `COPYRIGHT`, and not a source file that merely starts with such a word.
final RegExp _licenceFile = RegExp(
  r'^(license|licence|copying|notice|unlicense|copyright)([-_][a-z0-9._-]*?)?(\.(md|txt))?$',
  caseSensitive: false,
);

/// Folders of a package that hold no part of what is compiled into the library.
const Set<String> _skippedFolders = {'.git', 'target'};

void main(List<String> args) {
  final check = args.contains('--check');
  final metadata = jsonDecode(
    _run('cargo', [
      'metadata',
      '--format-version',
      '1',
      '--locked',
      '--offline',
    ]),
  ) as Map<String, Object?>;
  final root =
      (metadata['workspace_members']! as List<Object?>).single! as String;
  final packages = {
    for (final p
        in (metadata['packages']! as List<Object?>)
            .cast<Map<String, Object?>>())
      '${p['name']} ${p['version']}': p,
  };
  final tree = _run('cargo', [
    'tree',
    '-e',
    'normal',
    '--target',
    'all',
    '--prefix',
    'none',
    '--locked',
    '--offline',
  ]);
  final used = <String>{
    for (final line in const LineSplitter().convert(tree))
      if (line.trim().isNotEmpty)
        () {
          final parts = line.split(' ');
          return '${parts[0]} ${parts[1].substring(1)}';
        }(),
  };
  final crates = <Map<String, Object?>>[];
  for (final key in used) {
    final package = packages[key];
    if (package == null) {
      throw StateError('cargo tree names $key, which cargo metadata lacks');
    }
    if (package['id'] != root) {
      crates.add(package);
    }
  }
  crates.sort((a, b) {
    final byName = (a['name']! as String).compareTo(b['name']! as String);
    return byName != 0
        ? byName
        : (a['version']! as String).compareTo(b['version']! as String);
  });
  final locked = RegExp(
    r'^name = ',
    multiLine: true,
  ).allMatches(File('native/Cargo.lock').readAsStringSync()).length;

  // Each distinct licence text once, with every crate and file it comes from.
  final texts = <String, List<String>>{};
  final withoutFile = <String>[];
  for (final crate in crates) {
    final dir = File(crate['manifest_path']! as String).parent;
    final label = '${crate['name']} ${crate['version']}';
    final files = _licenceFiles(dir)..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) {
      withoutFile.add(label);
    }
    for (final file in files) {
      final text = utf8.decode(file.readAsBytesSync()).replaceAll('\r\n', '\n');
      final relative = file.path.substring(dir.path.length + 1);
      texts.putIfAbsent(text, () => []).add('$label ($relative)');
    }
  }

  const rule =
      '----------------------------------------------------------------';
  final out = StringBuffer()
    ..writeln('Third-party notices of the Rust crates')
    ..writeln()
    ..writeln(
      'The Rust core of open_transport_native (native/) is built from the crates that native/Cargo.lock locks, '
      '$locked entries. This file lists the ${crates.length} crates of the normal dependency tree of the library for '
      'every target ("cargo tree -e normal --target all"); the other locked crates are build-time or development '
      'dependencies, or belong to features this library does not use. The list includes crates of platforms the '
      'library is not built for here and procedural-macro crates that run at build time: it is a superset of what a '
      'binary contains. Each crate keeps its own licence. The texts below are the licence, copying, notice and '
      'copyright files of the crates, copied unchanged (a CRLF line end is written as LF) and attributed to the crates '
      'and files they come from; nothing in them is written here.',
    )
    ..writeln()
    ..writeln(
      'Nothing of this is published while open_transport_native has publish_to: none. A published archive or a binary '
      'of the library needs these notices with it. The file is generated: "dart run tool/rust_notices.dart" writes it '
      'and "dart run tool/rust_notices.dart --check" fails when Cargo.lock has moved on.',
    )
    ..writeln()
    ..writeln(rule)
    ..writeln(
      'Crates: name, version, licence as declared in Cargo.toml, source',
    )
    ..writeln(rule);
  for (final crate in crates) {
    final source =
        crate['repository'] ??
        crate['homepage'] ??
        'https://crates.io/crates/${crate['name']}';
    out.writeln(
      '${crate['name']} ${crate['version']}, ${crate['license'] ?? '(none declared)'}, $source',
    );
  }
  if (withoutFile.isNotEmpty) {
    out
      ..writeln()
      ..writeln(rule)
      ..writeln('Crates without a licence file in their package')
      ..writeln(rule)
      ..writeln(
        'These crates declare their licence in Cargo.toml (the list above) and ship no licence file, so no text is '
        'copied for them: ${withoutFile.join(', ')}.',
      );
  }
  var number = 0;
  for (final MapEntry(key: text, value: from) in texts.entries) {
    number++;
    out
      ..writeln()
      ..writeln(rule)
      ..writeln('Licence text $number, from: ${from.join('; ')}')
      ..writeln(rule)
      ..write(text.endsWith('\n') ? text : '$text\n');
  }

  final file = File(_output);
  final body = '$out';
  if (check) {
    if (!file.existsSync() || file.readAsStringSync() != body) {
      stderr.writeln(
        '$_output is not what native/Cargo.lock gives: run `dart run tool/rust_notices.dart`.',
      );
      exit(1);
    }
    stdout.writeln(
      '$_output is current (${crates.length} crates, ${texts.length} texts).',
    );
    return;
  }
  file.writeAsStringSync(body);
  stdout.writeln(
    'wrote $_output: ${crates.length} crates, ${texts.length} texts.',
  );
}

/// The licence files of the package in [dir], at its top level and in every folder below it.
List<File> _licenceFiles(Directory dir) => [
  for (final entity in dir.listSync(recursive: true, followLinks: false))
    if (entity is File &&
        _licenceFile.hasMatch(entity.uri.pathSegments.last) &&
        !entity.path
            .substring(dir.path.length)
            .split(Platform.pathSeparator)
            .any(_skippedFolders.contains))
      entity,
];

String _run(String executable, List<String> arguments) {
  final result = Process.runSync(
    executable,
    arguments,
    workingDirectory: 'native',
    stdoutEncoding: utf8,
  );
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    exit(2);
  }
  return result.stdout as String;
}
