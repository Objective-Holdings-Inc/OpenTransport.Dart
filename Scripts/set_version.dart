// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Sets and checks the version of the published packages of this workspace.
//
//   dart Scripts/set_version.dart set <version>     rewrite the tree to <version>
//   dart Scripts/set_version.dart bump <X.Y.Z>      move the whole tree to another release (VERSION too)
//   dart Scripts/set_version.dart check [<version>] refuse a tree that is not consistent
//   dart Scripts/set_version.dart order             the directories to publish, dependencies first
//
// All four take `--root <dir>` (default: the current directory).
//
// A package is published when its pubspec has no `publish_to: none`. The published packages move in lockstep:
// one version for all of them, `X.Y.Z` or `X.Y.Z-beta.N`, where X.Y.Z is the VERSION file. Every dependency
// of a workspace package on a published package (a development dependency too) has one form, built from that
// package's version V: `">=V <X.Y.(Z+1)"`. The registry refuses a constraint that allows a single version
// (`dart pub publish` warns and a warning is fatal), so the range is as narrow as it can be: it holds the
// release train of V and no other release. The script never guesses: a tree that is not already consistent is
// refused, and nothing is written unless the result is consistent too.
import 'dart:io';

/// The tree is not consistent, or the version asked for is not one this repository releases.
class ReleaseTreeException implements Exception {
  ReleaseTreeException(this.problems);

  final List<String> problems;

  @override
  String toString() => problems.join('\n');
}

final RegExp _versionPattern = RegExp(
  r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-beta\.[1-9][0-9]*)?$',
);
final RegExp _releasePattern = RegExp(
  r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$',
);
final RegExp _namePattern = RegExp(r'^name: ([a-z][a-z0-9_]*)$');
final RegExp _versionLine = RegExp(r'^version: ([^\s"#]+)$');
final RegExp _entryLine = RegExp(r'^  ([a-z][a-z0-9_]*):(.*)$');

/// `X.Y.(Z+1)` of a version `X.Y.Z` or `X.Y.Z-beta.N`.
String _nextPatch(String version) {
  final core = version.split('-').first.split('.');
  return '${core[0]}.${core[1]}.${int.parse(core[2]) + 1}';
}

/// The one form of a dependency on a published package at [version].
String _constraint(String version) => '">=$version <${_nextPatch(version)}"';

class _Entry {
  _Entry(this.line, this.name, this.value);

  final int line;
  final String name;
  String value;
}

class _Package {
  _Package(this.dir, this.path, this.lines);

  /// The directory name under `packages`.
  final String dir;
  final String path;
  final List<String> lines;
  String? name;
  String? version;
  int versionLine = -1;
  bool published = true;
  final List<_Entry> dependencies = [];
}

class _Tree {
  _Tree(this.root);

  final String root;
  String? release;
  bool releaseChanged = false;
  final List<_Package> packages = [];
  final List<String> problems = [];
  final Map<String, List<String>> changelogs = {};

  static _Tree load(String root) {
    final tree = _Tree(root);
    final versionFile = File('$root/VERSION');
    if (!versionFile.existsSync()) {
      tree.problems.add('VERSION: not found in $root');
    } else {
      final text = versionFile.readAsStringSync().trim();
      if (_releasePattern.hasMatch(text)) {
        tree.release = text;
      } else {
        tree.problems.add('VERSION: "$text" is not X.Y.Z');
      }
    }
    final packagesDir = Directory('$root/packages');
    final dirs = packagesDir.existsSync()
        ? (packagesDir.listSync().whereType<Directory>().toList()
            ..sort((a, b) => a.path.compareTo(b.path)))
        : <Directory>[];
    for (final d in dirs) {
      final file = File('${d.path}/pubspec.yaml');
      if (!file.existsSync()) continue;
      final dir = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final package = _Package(
        dir,
        'packages/$dir/pubspec.yaml',
        file.readAsStringSync().split('\n'),
      );
      tree._parse(package);
      tree.packages.add(package);
      final changelog = File('${d.path}/CHANGELOG.md');
      if (changelog.existsSync()) {
        tree.changelogs[dir] = changelog.readAsStringSync().split('\n');
      }
    }
    return tree;
  }

  void _parse(_Package p) {
    var section = '';
    for (var i = 0; i < p.lines.length; i++) {
      final line = p.lines[i];
      if (line.isEmpty || line.startsWith('#')) continue;
      if (!line.startsWith(' ')) {
        section = line.endsWith(':') ? line.substring(0, line.length - 1) : '';
        final name = _namePattern.firstMatch(line);
        if (name != null) p.name = name.group(1);
        if (line.startsWith('name:') && name == null) {
          problems.add('${p.path}: the name line is not "name: <identifier>"');
        }
        if (line.startsWith('version:')) {
          final m = _versionLine.firstMatch(line);
          if (m == null) {
            problems.add(
              '${p.path}: the version line is not an unquoted "version: <version>"',
            );
          } else {
            p
              ..version = m.group(1)
              ..versionLine = i;
          }
        }
        if (line.startsWith('publish_to:')) {
          if (line == 'publish_to: none') {
            p.published = false;
          } else {
            problems.add(
              '${p.path}: publish_to is "${line.substring(11).trim()}", only "none" is allowed',
            );
          }
        }
        continue;
      }
      if (section != 'dependencies' && section != 'dev_dependencies') continue;
      final m = _entryLine.firstMatch(line);
      if (m == null) continue;
      var value = m.group(2)!;
      final comment = value.indexOf(' #');
      if (comment >= 0) value = value.substring(0, comment);
      p.dependencies.add(_Entry(i, m.group(1)!, value.trim()));
    }
    if (p.name == null) problems.add('${p.path}: no name line');
    if (p.version == null &&
        !problems.any((e) => e.startsWith('${p.path}: the version'))) {
      problems.add('${p.path}: no version line');
    }
  }

  List<_Package> get published => [
    for (final p in packages)
      if (p.published) p,
  ];

  _Package? _byName(String name) {
    for (final p in packages) {
      if (p.name == name) return p;
    }
    return null;
  }

  /// Every problem of the tree; with [expected], the published version must be that one.
  List<String> check({String? expected}) {
    final found = [...problems];
    final pub = published;
    for (final p in packages) {
      if (p.name != null && p.name != p.dir) {
        found.add(
          '${p.path}: the package is named "${p.name}" but its directory is "${p.dir}"',
        );
      }
    }
    final versions = {
      for (final p in pub)
        if (p.version != null) p.version!,
    };
    if (versions.length > 1) {
      found.add(
        'the published packages have different versions: ${[for (final p in pub) '${p.name} ${p.version}'].join(', ')}',
      );
    }
    for (final p in pub) {
      final v = p.version;
      if (v == null) continue;
      if (!_versionPattern.hasMatch(v)) {
        found.add('${p.path}: version "$v" is not X.Y.Z or X.Y.Z-beta.N');
      } else if (release != null && v.split('-').first != release) {
        found.add(
          '${p.path}: version "$v" is not a version of the VERSION file ($release)',
        );
      }
      if (expected != null && v != expected) {
        found.add('${p.path}: version is "$v", expected "$expected"');
      }
      final changelog = changelogs[p.dir];
      final core = v.split('-').first;
      if (changelog == null || !changelog.contains('## $core')) {
        found.add('packages/${p.dir}/CHANGELOG.md: no "## $core" heading');
      } else if (!changelog.join('\n').contains(v)) {
        // The registry's own rule (pub's changelog validator): the text names the version.
        found.add('packages/${p.dir}/CHANGELOG.md: does not mention $v');
      }
    }
    for (final p in packages) {
      for (final e in p.dependencies) {
        final target = _byName(e.name);
        if (target == null) continue;
        if (!target.published) {
          if (p.published) {
            found.add(
              '${p.path}: the published package ${p.name} depends on ${e.name}, which is not published (publish_to: none)',
            );
          }
          continue;
        }
        final v = target.version;
        if (v == null || !_versionPattern.hasMatch(v)) continue;
        if (e.value != _constraint(v)) {
          found.add(
            '${p.path} line ${e.line + 1}: the constraint on ${e.name} is "${e.value}", it must be ${_constraint(v)}',
          );
        }
      }
    }
    found.addAll(_cycles());
    return found;
  }

  List<String> _cycles() {
    final names = {
      for (final p in published)
        if (p.name != null) p.name!,
    };
    final remaining = {
      for (final p in published)
        if (p.name != null)
          p.name!: {
            for (final e in p.dependencies)
              if (names.contains(e.name) && e.name != p.name) e.name,
          },
    };
    while (remaining.isNotEmpty) {
      final ready = [
        for (final e in remaining.entries)
          if (e.value.isEmpty) e.key,
      ];
      if (ready.isEmpty) {
        return [
          'the published packages have a dependency cycle among ${remaining.keys.toList()..sort()}',
        ];
      }
      ready.forEach(remaining.remove);
      for (final deps in remaining.values) {
        deps.removeAll(ready);
      }
    }
    return [];
  }

  /// Rewrites the lines to [version]; the caller checks the result. The registry wants the changelog to
  /// name the version, so a beta gets a heading of its own above the notes of its release.
  void rewrite(String version) {
    final core = version.split('-').first;
    for (final p in published) {
      p.lines[p.versionLine] = 'version: $version';
      p.version = version;
      final changelog = changelogs[p.dir]!;
      if (version != core && !changelog.contains('## $version')) {
        changelog.insertAll(changelog.indexOf('## $core'), [
          '## $version',
          '',
          'A beta of $core. The notes of $core below are what it carries.',
          '',
        ]);
      }
    }
    for (final p in packages) {
      for (final e in p.dependencies) {
        final target = _byName(e.name);
        if (target == null || !target.published) continue;
        final line = p.lines[e.line];
        final prefix = line.substring(0, line.indexOf(':') + 1);
        final comment = line.contains(' #')
            ? line.substring(line.indexOf(' #'))
            : '';
        e.value = _constraint(version);
        p.lines[e.line] = '$prefix ${e.value}$comment';
      }
    }
  }

  void write() {
    if (releaseChanged) {
      File('$root/VERSION').writeAsStringSync('$release\n');
    }
    for (final p in packages) {
      File('$root/${p.path}').writeAsStringSync(p.lines.join('\n'));
    }
    for (final p in published) {
      File('$root/packages/${p.dir}/CHANGELOG.md')
          .writeAsStringSync(changelogs[p.dir]!.join('\n'));
    }
  }
}

/// Every problem of the tree under [root]; empty when it is consistent. With [expected] the published
/// packages must be at that version.
List<String> checkTree(String root, {String? expected}) =>
    _Tree.load(root).check(expected: expected);

/// Sets the published packages and every constraint on them to [version]. Throws [ReleaseTreeException] and
/// writes nothing when [version] is not `X.Y.Z` or `X.Y.Z-beta.N` of the VERSION file, or the tree is
/// inconsistent before or after.
void setVersion(String root, String version) {
  if (!_versionPattern.hasMatch(version)) {
    throw ReleaseTreeException([
      'version "$version" is not X.Y.Z or X.Y.Z-beta.N',
    ]);
  }
  final tree = _Tree.load(root);
  final before = tree.check();
  if (before.isNotEmpty) throw ReleaseTreeException(before);
  if (version.split('-').first != tree.release) {
    throw ReleaseTreeException([
      'version "$version" is not a version of the VERSION file (${tree.release})',
    ]);
  }
  tree.rewrite(version);
  final after = tree.check(expected: version);
  if (after.isNotEmpty) throw ReleaseTreeException(after);
  tree.write();
}

/// Moves the tree to the release [release] (`X.Y.Z`): the VERSION file, the published versions and every
/// constraint on them. Each published changelog must already have its `## X.Y.Z` heading. Throws
/// [ReleaseTreeException] and writes nothing when the tree is inconsistent before or after.
void bumpRelease(String root, String release) {
  if (!_releasePattern.hasMatch(release)) {
    throw ReleaseTreeException(['release "$release" is not X.Y.Z']);
  }
  final tree = _Tree.load(root);
  final before = tree.check();
  if (before.isNotEmpty) throw ReleaseTreeException(before);
  tree
    ..release = release
    ..releaseChanged = true
    ..rewrite(release);
  final after = tree.check(expected: release);
  if (after.isNotEmpty) throw ReleaseTreeException(after);
  tree.write();
}

/// The directories of the published packages, relative to [root], each after the packages it depends on.
List<String> publishOrder(String root) {
  final tree = _Tree.load(root);
  final problems = tree.check();
  if (problems.isNotEmpty) throw ReleaseTreeException(problems);
  final pending = {
    for (final p in tree.published)
      p.name!: {
        for (final e in p.dependencies)
          if (tree._byName(e.name)?.published ?? false) e.name,
      },
  };
  final order = <String>[];
  while (pending.isNotEmpty) {
    final ready = [
      for (final e in pending.entries)
        if (e.value.isEmpty) e.key,
    ]..sort();
    order.addAll(ready.map((n) => 'packages/$n'));
    ready.forEach(pending.remove);
    for (final deps in pending.values) {
      deps.removeAll(ready);
    }
  }
  return order;
}

const _usage = '''
usage: dart Scripts/set_version.dart set <version> [--root <dir>]
       dart Scripts/set_version.dart bump <X.Y.Z> [--root <dir>]
       dart Scripts/set_version.dart check [<version>] [--root <dir>]
       dart Scripts/set_version.dart order [--root <dir>]''';

Future<void> main(List<String> arguments) async {
  var root = '.';
  final args = <String>[];
  for (var i = 0; i < arguments.length; i++) {
    if (arguments[i] == '--root') {
      if (i + 1 >= arguments.length) _usageError('--root needs a directory');
      root = arguments[++i];
    } else {
      args.add(arguments[i]);
    }
  }
  if (args.isEmpty) _usageError('no command');
  try {
    switch (args[0]) {
      case 'set':
        if (args.length != 2) _usageError('set takes one version');
        setVersion(root, args[1]);
      case 'bump':
        if (args.length != 2) _usageError('bump takes one release');
        bumpRelease(root, args[1]);
      case 'check':
        if (args.length > 2) _usageError('check takes at most one version');
        final problems = checkTree(
          root,
          expected: args.length == 2 ? args[1] : null,
        );
        if (problems.isNotEmpty) throw ReleaseTreeException(problems);
      case 'order':
        if (args.length != 1) _usageError('order takes no argument');
        publishOrder(root).forEach(stdout.writeln);
      default:
        _usageError('unknown command "${args[0]}"');
    }
  } on ReleaseTreeException catch (e) {
    stderr.writeln('refused:');
    for (final p in e.problems) {
      stderr.writeln('  $p');
    }
    exit(1);
  }
}

Never _usageError(String message) {
  stderr
    ..writeln(message)
    ..writeln(_usage);
  exit(64);
}
