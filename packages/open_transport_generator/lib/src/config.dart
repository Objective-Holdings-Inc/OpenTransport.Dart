import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'text_safety.dart';

/// The configuration of one generator run: layout and tooling only. There is no wire option: every wire form is
/// fixed by the specification (design lock D1).
final class GeneratorConfig {
  /// Creates a configuration with absolute paths.
  const GeneratorConfig({
    required this.directory,
    required this.catalogPath,
    required this.outputPath,
    required this.library,
    required this.buildRunner,
  });

  /// Reads the YAML text of a config file located in [directory]. Relative paths are relative to [directory]. Throws
  /// a [FormatException] that names the key for an unknown key, a missing required key or a value of the wrong type.
  factory GeneratorConfig.parse(String text, {required String directory}) {
    final Object? document;
    try {
      document = loadYaml(text);
    } on YamlException catch (e) {
      throw FormatException('the config is not YAML: ${e.message}');
    }
    if (document is! YamlMap) {
      throw const FormatException('the config is a map of keys');
    }
    final YamlMap map = document;
    for (final key in map.keys) {
      if (!_keys.contains(key)) {
        throw FormatException(
          'unknown key "${visible('$key')}" in the config; the keys are ${_keys.join(', ')}',
        );
      }
    }
    String? string(String key) {
      final value = map[key];
      if (value == null) {
        return null;
      }
      if (value is! String || value.isEmpty) {
        throw FormatException('"$key" is a non-empty string');
      }
      return value;
    }

    bool boolean(String key, {required bool fallback}) {
      final value = map[key];
      if (value == null) {
        return fallback;
      }
      if (value is! bool) {
        throw FormatException('"$key" is true or false');
      }
      return value;
    }

    final catalog = string('catalog');
    if (catalog == null) {
      throw const FormatException('"catalog" is required');
    }
    final output = string('output') ?? 'lib/src/generated';
    final library = string('library') ?? p.basename(p.normalize(output));
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(library)) {
      throw FormatException(
        '"library" is a snake_case name, not "${visible(library)}"',
      );
    }
    return GeneratorConfig(
      directory: directory,
      catalogPath: p.normalize(p.join(directory, catalog)),
      outputPath: p.normalize(p.join(directory, output)),
      library: library,
      buildRunner: boolean('build_runner', fallback: true),
    );
  }

  static const List<String> _keys = [
    'catalog',
    'output',
    'library',
    'build_runner',
  ];

  /// The folder of the config file; the project (the nearest folder with a `pubspec.yaml`) is found from it.
  final String directory;

  /// The catalog file.
  final String catalogPath;

  /// The output folder.
  final String outputPath;

  /// The name of the barrel file, without `.dart`.
  final String library;

  /// Whether to run `build_runner` for `dart_mappable` after generating.
  final bool buildRunner;
}
