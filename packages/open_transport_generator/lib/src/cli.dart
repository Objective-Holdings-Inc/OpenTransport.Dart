// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'catalog_reader.dart';
import 'config.dart';
import 'finding.dart';
import 'generator.dart';
import 'text_safety.dart';

/// Runs the command line: `generate --config open_transport.yaml [--check]`. Returns the exit code: 0 on success,
/// 64 for a usage or config error, 1 when the catalog is refused, a step fails or `--check` finds the output out of
/// date. Messages go to [out] and [err].
Future<int> runGenerator(
  List<String> arguments, {
  required StringSink out,
  required StringSink err,
}) async {
  final parser = ArgParser()
    ..addOption(
      'config',
      abbr: 'c',
      help: 'The config file.',
      defaultsTo: 'open_transport.yaml',
    )
    ..addFlag(
      'check',
      negatable: false,
      help: 'Generate in memory and fail when the output on disk differs.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');
  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    err
      ..writeln(e.message)
      ..writeln(parser.usage);
    return 64;
  }
  if (args.flag('help')) {
    out
      ..writeln(
        'Generates Dart types, OpenTransport codecs and typed session clients from a catalog.',
      )
      ..writeln()
      ..writeln('Usage: dart run open_transport_generator:generate [options]')
      ..writeln(parser.usage);
    return 0;
  }
  if (args.rest.isNotEmpty) {
    err
      ..writeln(
        'unexpected argument${args.rest.length == 1 ? '' : 's'}: ${args.rest.map(visible).join(' ')}',
      )
      ..writeln(parser.usage);
    return 64;
  }
  final configFile = File(args.option('config')!);
  if (FileSystemEntity.typeSync(configFile.path) != FileSystemEntityType.file) {
    err.writeln(
      'the config file ${visible(configFile.path)} does not exist or is not a file',
    );
    return 64;
  }
  final GeneratorConfig config;
  try {
    config = GeneratorConfig.parse(
      utf8.decode(configFile.readAsBytesSync()),
      directory: p.dirname(configFile.absolute.path),
    );
  } on FileSystemException catch (e) {
    err.writeln('cannot read the config file: ${_describe(e)}');
    return 64;
  } on FormatException catch (e) {
    err.writeln(
      '${visible(configFile.path)}: ${visible(e.message)}${e.source is List<int> ? ' (the file is not UTF-8)' : ''}',
    );
    return 64;
  }
  final catalogFile = File(config.catalogPath);
  final catalogType = FileSystemEntity.typeSync(catalogFile.path);
  if (catalogType == FileSystemEntityType.notFound) {
    err.writeln('the catalog ${visible(config.catalogPath)} does not exist');
    return 64;
  }
  final Map<String, String> files;
  try {
    final catalog = readCatalogBytes(_readCatalog(catalogFile));
    files = generateCatalog(
      catalog,
      library: config.library,
      typesLibrary: config.typesLibrary,
    );
    out.writeln(
      'catalog "${visible(catalog.title)}" ${catalog.apiVersion}: ${catalog.types.length} types, '
      '${catalog.closedUses.length} closed generic uses'
      '${catalog.services.isEmpty ? '' : ', ${catalog.services.length} services'}',
    );
  } on CatalogRefusal catch (e) {
    err.writeln('${visible(config.catalogPath)} is refused:');
    for (final finding in e.findings) {
      err.writeln('  $finding');
    }
    return 1;
  } on FileSystemException catch (e) {
    err.writeln(
      '${visible(config.catalogPath)} cannot be read: ${_describe(e)}',
    );
    return 1;
  }
  try {
    return await _write(
      config,
      files,
      check: args.flag('check'),
      out: out,
      err: err,
    );
  } on FileSystemException catch (e) {
    err.writeln(_describe(e));
    return 1;
  }
}

/// The most bytes of a catalog the generator reads: nothing real comes near it, and the parser holds the whole text.
const int maxCatalogBytes = 16 * 1024 * 1024;

/// The bytes of the catalog file, or a [CatalogRefusal] that says it is no file or too large.
List<int> _readCatalog(File file) {
  if (FileSystemEntity.typeSync(file.path) != FileSystemEntityType.file) {
    throw CatalogRefusal([
      const Finding('schema', '', 'the catalog is not a file'),
    ]);
  }
  final size = file.lengthSync();
  if (size > maxCatalogBytes) {
    throw CatalogRefusal([
      Finding(
        'catalog-too-large',
        '',
        'the catalog has $size bytes, more than the limit of $maxCatalogBytes bytes',
      ),
    ]);
  }
  return file.readAsBytesSync();
}

/// A file system failure on one line, with the text of the OS and the path escaped.
String _describe(FileSystemException e) => visible(
  [
    e.message,
    if (e.path != null && e.path!.isNotEmpty) e.path!,
    if (e.osError != null) e.osError!.message,
  ].join(': '),
);

/// Refuses a symbolic link where the generator writes: a link planted in the output folder would send the write to
/// wherever it points.
void _requireNotLink(File file) {
  if (FileSystemEntity.isLinkSync(file.path)) {
    throw FileSystemException(
      'refusing to write through a symbolic link',
      file.path,
    );
  }
}

/// Writes [files] into the output folder, or with [check] compares them with it; then runs `build_runner`.
Future<int> _write(
  GeneratorConfig config,
  Map<String, String> files, {
  required bool check,
  required StringSink out,
  required StringSink err,
}) async {
  final output = Directory(config.outputPath);
  final stale = _staleFiles(output, files);
  // Everything that can fail before a file is written is checked first: a project that cannot run `build_runner` gets
  // no half-written output.
  final project = config.buildRunner && !check
      ? _buildRunnerProject(config, err)
      : null;
  if (config.buildRunner && !check && project == null) {
    return 1;
  }
  if (check) {
    final problems = <String>[
      for (final entry in files.entries)
        if (_read(File(p.join(output.path, entry.key))) != entry.value)
          'out of date: ${entry.key}',
      for (final name in stale) 'stale: $name',
    ];
    if (problems.isNotEmpty) {
      problems.forEach(err.writeln);
      return 1;
    }
    out.writeln('the generated files are up to date');
    return 0;
  }
  // A symbolic link at any target refuses the whole run before the first file is written.
  for (final name in files.keys) {
    _requireNotLink(File(p.join(output.path, name)));
  }
  var written = 0;
  output.createSync(recursive: true);
  for (final entry in files.entries) {
    final file = File(p.join(output.path, entry.key));
    if (_read(file) != entry.value) {
      file.writeAsStringSync(entry.value);
      written++;
    }
  }
  for (final name in stale) {
    File(p.join(output.path, name)).deleteSync();
    if (name.endsWith('.mapper.dart')) {
      continue;
    }
    final mapper = File(
      p.join(output.path, '${p.basenameWithoutExtension(name)}.mapper.dart'),
    );
    if (mapper.existsSync()) {
      mapper.deleteSync();
    }
  }
  out.writeln(
    'wrote $written of ${files.length} files to ${config.outputPath} '
    '(${files.length - written} unchanged, ${stale.length} removed)',
  );
  if (project == null) {
    // No build_runner step: a run against existing types has no part file to build, and says nothing of it.
    if (config.typesLibrary == null) {
      out.writeln(
        'build_runner is off: run `dart run build_runner build` for the dart_mappable part files',
      );
    }
    return 0;
  }
  return _buildRunner(project, out, err);
}

String? _read(File file) => file.existsSync() ? file.readAsStringSync() : null;

/// The files of the output folder that are no longer output of this run: a file that carries the generator's marker and
/// is not in [files] (output of an earlier run for a type the catalog no longer has), and a `dart_mappable` part file
/// whose library this run writes without the `part` directive (a folder that moves to `types_library`).
List<String> _staleFiles(Directory output, Map<String, String> files) {
  if (!output.existsSync()) {
    return const [];
  }
  bool isStale(File entity) {
    final name = p.basename(entity.path);
    if (!name.endsWith('.dart')) {
      return false;
    }
    if (!name.endsWith('.mapper.dart')) {
      return !files.containsKey(name) && _firstLine(entity) == generatedMarker;
    }
    final library =
        files['${name.substring(0, name.length - '.mapper.dart'.length)}.dart'];
    return library != null && !library.contains("part '$name';");
  }

  return [
    for (final entity in output.listSync(followLinks: false).whereType<File>())
      if (isStale(entity)) p.basename(entity.path),
  ]..sort();
}

String _firstLine(File file) =>
    const LineSplitter().convert(file.readAsStringSync()).firstOrNull ?? '';

/// The nearest folder at or above [start] that holds a `pubspec.yaml`.
Directory? _projectOf(String start) {
  var current = Directory(start);
  while (true) {
    if (File(p.join(current.path, 'pubspec.yaml')).existsSync()) {
      return current;
    }
    final parent = current.parent;
    if (parent.path == current.path) {
      return null;
    }
    current = parent;
  }
}

/// The project that runs `build_runner` for the config, or null after a message on [err]: there is no `pubspec.yaml`, it
/// is not YAML, it lacks a package the generated code needs (which are named), or the running executable is not `dart`.
Directory? _buildRunnerProject(GeneratorConfig config, StringSink err) {
  final project = _projectOf(config.directory);
  if (project == null) {
    err.writeln('no pubspec.yaml at or above ${config.directory}');
    return null;
  }
  final Object? pubspec;
  try {
    pubspec = loadYaml(
      File(p.join(project.path, 'pubspec.yaml')).readAsStringSync(),
    );
  } on YamlException catch (e) {
    err.writeln(
      '${p.join(project.path, 'pubspec.yaml')} is not YAML: ${e.message}',
    );
    return null;
  }
  final declared = <String>{
    for (final section in const ['dependencies', 'dev_dependencies'])
      if (pubspec is YamlMap && pubspec[section] is YamlMap)
        ...(pubspec[section] as YamlMap).keys.whereType<String>(),
  };
  final missing = [
    for (final name in const [
      'build_runner',
      'dart_mappable',
      'dart_mappable_builder',
      'open_transport',
      'uuid',
    ])
      if (!declared.contains(name)) name,
  ];
  if (missing.isNotEmpty) {
    err.writeln(
      '${p.join(project.path, 'pubspec.yaml')} does not depend on ${missing.join(', ')}; '
      'the generated code needs them (build_runner and dart_mappable_builder as dev dependencies)',
    );
    return null;
  }
  final dart = Platform.resolvedExecutable;
  if (!p.basenameWithoutExtension(dart).startsWith('dart')) {
    err.writeln(
      'cannot find the dart executable ($dart is not it); run the generator with `dart run`, or set build_runner: false',
    );
    return null;
  }
  return project;
}

/// Runs `build_runner build` in [project] so `dart_mappable` writes its part files.
Future<int> _buildRunner(
  Directory project,
  StringSink out,
  StringSink err,
) async {
  final dart = Platform.resolvedExecutable;
  out.writeln('running build_runner in ${project.path}');
  final result = await Process.run(dart, [
    'run',
    'build_runner',
    'build',
    '--delete-conflicting-outputs',
  ], workingDirectory: project.path);
  if (result.exitCode != 0) {
    err
      ..write(result.stdout)
      ..write(result.stderr)
      ..writeln(
        'build_runner failed with exit code ${result.exitCode}; the generated files in the output folder are complete, '
        'the part files of dart_mappable are not',
      );
    return 1;
  }
  out.writeln('build_runner finished');
  return 0;
}
