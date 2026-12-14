// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:io';

import 'package:test/test.dart';

import '../set_version.dart';

/// A tree of four workspace packages: `core_pkg` and `socket_pkg` and `gen_pkg` are published, `native_pkg`
/// is not (`publish_to: none`). `socket_pkg` and `native_pkg` depend on `core_pkg`, `gen_pkg` has it as a
/// development dependency.
class Fixture {
  Fixture(this.root);

  final Directory root;

  static Fixture create({String version = '0.1.0'}) {
    final root = Directory.systemTemp.createTempSync('set_version_test_');
    File('${root.path}/VERSION').writeAsStringSync('0.1.0\n');
    return Fixture(root)
      ..package('core_pkg', version: version)
      ..package(
        'socket_pkg',
        version: version,
        dependencies: {'core_pkg': _range(version)},
      )
      ..package(
        'gen_pkg',
        version: version,
        devDependencies: {'core_pkg': _range(version)},
      )
      ..package(
        'native_pkg',
        version: '0.1.0',
        published: false,
        dependencies: {'core_pkg': _range(version)},
      );
  }

  static String _range(String version) {
    final core = version.split('-').first.split('.');
    return '">=$version <${core[0]}.${core[1]}.${int.parse(core[2]) + 1}"';
  }

  void package(
    String name, {
    required String version,
    bool published = true,
    Map<String, String> dependencies = const {},
    Map<String, String> devDependencies = const {},
    String? changelogHeading,
  }) {
    final dir = Directory('${root.path}/packages/$name')
      ..createSync(recursive: true);
    final b = StringBuffer()
      ..writeln('name: $name')
      ..writeln('description: A test package.')
      ..writeln('version: $version');
    if (!published) b.writeln('publish_to: none');
    b
      ..writeln('resolution: workspace')
      ..writeln()
      ..writeln('environment:')
      ..writeln('  sdk: ^3.14.0')
      ..writeln()
      ..writeln('dependencies:')
      ..writeln('  # a comment that must survive')
      ..writeln('  meta: ^1.15.0');
    dependencies.forEach((k, v) => b.writeln('  $k: $v'));
    b
      ..writeln()
      ..writeln('dev_dependencies:')
      ..writeln('  test: ^1.26.3');
    devDependencies.forEach((k, v) => b.writeln('  $k: $v'));
    File('${dir.path}/pubspec.yaml').writeAsStringSync(b.toString());
    File('${dir.path}/CHANGELOG.md').writeAsStringSync(
      '# Changelog\n\n${changelogHeading ?? '## 0.1.0'}\n\n- First.\n',
    );
  }

  File pubspec(String name) => File('${root.path}/packages/$name/pubspec.yaml');

  String read(String name) => pubspec(name).readAsStringSync();

  void replace(String name, Pattern from, String to) {
    final text = read(name);
    expect(text, contains(from), reason: 'the fixture changed');
    pubspec(name).writeAsStringSync(text.replaceFirst(from, to));
  }

  Map<String, String> snapshot() => {
    for (final e in root.listSync(recursive: true).whereType<File>())
      e.path: e.readAsStringSync(),
  };

  void dispose() => root.deleteSync(recursive: true);
}

void main() {
  late Fixture fx;

  setUp(() => fx = Fixture.create());
  tearDown(() => fx.dispose());

  group('check', () {
    test('a consistent tree has no problems', () {
      expect(checkTree(fx.root.path), isEmpty);
    });

    test('this repository is consistent', () {
      final repo = Directory.current.path;
      expect(
        File('$repo/VERSION').existsSync(),
        isTrue,
        reason: 'run the tests from the repository root',
      );
      expect(checkTree(repo), isEmpty);
    });

    test(
      'the expected version must be the version of every published package',
      () {
        expect(checkTree(fx.root.path, expected: '0.1.0'), isEmpty);
        expect(
          checkTree(fx.root.path, expected: '0.1.0-beta.1'),
          contains(contains('0.1.0-beta.1')),
        );
      },
    );

    test('published packages with different versions are refused', () {
      // Each package is consistent on its own (version, constraints on it, changelog), so only the
      // lockstep rule can refuse the tree.
      File('${fx.root.path}/packages/socket_pkg/CHANGELOG.md')
          .writeAsStringSync('# Changelog\n\n## 0.1.0-beta.1\n\n## 0.1.0\n');
      fx.replace('socket_pkg', 'version: 0.1.0', 'version: 0.1.0-beta.1');
      expect(checkTree(fx.root.path), contains(contains('different versions')));
    });

    test(
      'a trailing comment on a constraint is kept and the constraint is judged',
      () {
        fx.replace(
          'socket_pkg',
          '">=0.1.0 <0.1.1"',
          '">=0.1.0 <0.1.1" # the same release',
        );
        expect(checkTree(fx.root.path), isEmpty);
        setVersion(fx.root.path, '0.1.0-beta.2');
        expect(
          fx.read('socket_pkg'),
          contains('  core_pkg: ">=0.1.0-beta.2 <0.1.1" # the same release\n'),
        );
      },
    );

    test(
      'a version that is not the VERSION file or a beta of it is refused',
      () {
        for (final name in ['core_pkg', 'socket_pkg', 'gen_pkg']) {
          fx.replace(name, 'version: 0.1.0', 'version: 0.2.0');
        }
        expect(checkTree(fx.root.path), contains(contains('VERSION')));
      },
    );

    test('a caret constraint is refused', () {
      fx.replace('socket_pkg', '">=0.1.0 <0.1.1"', '^0.1.0');
      expect(checkTree(fx.root.path), contains(contains('socket_pkg')));
    });

    test('an exact single-version constraint is refused', () {
      fx.replace('socket_pkg', '">=0.1.0 <0.1.1"', '0.1.0');
      expect(checkTree(fx.root.path), contains(contains('socket_pkg')));
    });

    test('a constraint of another release is refused', () {
      fx.replace('socket_pkg', '">=0.1.0 <0.1.1"', '">=0.1.0-beta.1 <0.1.1"');
      expect(checkTree(fx.root.path), contains(contains('socket_pkg')));
    });

    test('a development dependency is held to the same constraint', () {
      fx.replace('gen_pkg', '">=0.1.0 <0.1.1"', 'any');
      expect(checkTree(fx.root.path), contains(contains('gen_pkg')));
    });

    test('the unpublished package is held to the same constraint', () {
      fx.replace('native_pkg', '">=0.1.0 <0.1.1"', '^0.1.0');
      expect(checkTree(fx.root.path), contains(contains('native_pkg')));
    });

    test('a dependency in block form is refused', () {
      fx.replace(
        'socket_pkg',
        '  core_pkg: ">=0.1.0 <0.1.1"',
        '  core_pkg:\n    path: ../core_pkg',
      );
      expect(checkTree(fx.root.path), contains(contains('socket_pkg')));
    });

    test(
      'a published package that depends on an unpublished one is refused',
      () {
        fx.replace(
          'socket_pkg',
          '  meta: ^1.15.0',
          '  meta: ^1.15.0\n  native_pkg: ">=0.1.0 <0.1.1"',
        );
        expect(checkTree(fx.root.path), contains(contains('native_pkg')));
      },
    );

    test('a published package with no changelog heading for its version is refused', () {
      fx.package(
        'gen_pkg',
        version: '0.1.0',
        devDependencies: {'core_pkg': '">=0.1.0 <0.1.1"'},
        changelogHeading: '## 0.0.9',
      );
      expect(checkTree(fx.root.path), contains(contains('CHANGELOG')));
    });

    test('a changelog that does not name the version is refused', () {
      setVersion(fx.root.path, '0.1.0-beta.1');
      File('${fx.root.path}/packages/core_pkg/CHANGELOG.md')
          .writeAsStringSync('# Changelog\n\n## 0.1.0\n\n- First.\n');
      expect(
        checkTree(fx.root.path, expected: '0.1.0-beta.1'),
        contains(contains('core_pkg/CHANGELOG.md')),
      );
    });

    test('a directory that is not named for its package is refused', () {
      fx.replace('core_pkg', 'name: core_pkg', 'name: other_pkg');
      expect(checkTree(fx.root.path), contains(contains('core_pkg')));
    });

    test('a publish_to that is not none is refused', () {
      fx.replace(
        'core_pkg',
        'version: 0.1.0\n',
        'version: 0.1.0\npublish_to: https://example.org\n',
      );
      expect(checkTree(fx.root.path), contains(contains('publish_to')));
    });

    test('a version line that is quoted is refused', () {
      fx.replace('core_pkg', 'version: 0.1.0', 'version: "0.1.0"');
      expect(checkTree(fx.root.path), contains(contains('core_pkg')));
    });

    test('a cycle among published packages is refused', () {
      fx.replace(
        'core_pkg',
        '  meta: ^1.15.0',
        '  meta: ^1.15.0\n  socket_pkg: ">=0.1.0 <0.1.1"',
      );
      expect(checkTree(fx.root.path), contains(contains('cycle')));
    });
  });

  group('set', () {
    test(
      'sets the version and the constraints of every package that holds them',
      () {
        setVersion(fx.root.path, '0.1.0-beta.3');
        for (final name in ['core_pkg', 'socket_pkg', 'gen_pkg']) {
          expect(fx.read(name), contains('\nversion: 0.1.0-beta.3\n'));
        }
        for (final name in ['socket_pkg', 'native_pkg']) {
          expect(
            fx.read(name),
            contains('\n  core_pkg: ">=0.1.0-beta.3 <0.1.1"\n'),
          );
        }
        expect(
          fx.read('gen_pkg'),
          contains('\n  core_pkg: ">=0.1.0-beta.3 <0.1.1"\n'),
        );
        expect(checkTree(fx.root.path, expected: '0.1.0-beta.3'), isEmpty);
      },
    );

    test('leaves the unpublished version and every other line as it was', () {
      final before = fx.snapshot();
      setVersion(fx.root.path, '0.1.0-beta.3');
      expect(fx.read('native_pkg'), contains('\nversion: 0.1.0\n'));
      final after = fx.snapshot();
      for (final entry in before.entries.where(
        (e) => e.key.endsWith('pubspec.yaml'),
      )) {
        final changed = entry.value.split('\n');
        final now = after[entry.key]!.split('\n');
        expect(now.length, changed.length, reason: entry.key);
        for (var i = 0; i < now.length; i++) {
          if (now[i] != changed[i]) {
            expect(
              now[i],
              anyOf(
                startsWith('version: 0.1.0-beta.3'),
                contains('core_pkg: ">=0.1.0-beta.3 <0.1.1"'),
              ),
              reason: '${entry.key} line ${i + 1}',
            );
          }
        }
      }
      expect(
        fx.read('socket_pkg'),
        contains('  # a comment that must survive\n'),
      );
    });

    test(
      'gives a beta its own changelog heading above the notes of its release',
      () {
        setVersion(fx.root.path, '0.1.0-beta.3');
        for (final name in ['core_pkg', 'socket_pkg', 'gen_pkg']) {
          expect(
            File('${fx.root.path}/packages/$name/CHANGELOG.md')
                .readAsStringSync(),
            '# Changelog\n\n## 0.1.0-beta.3\n\n'
            'A beta of 0.1.0. The notes of 0.1.0 below are what it carries.\n\n'
            '## 0.1.0\n\n- First.\n',
          );
        }
      },
    );

    test('leaves the changelog of a release as it was', () {
      final before = File('${fx.root.path}/packages/core_pkg/CHANGELOG.md')
          .readAsStringSync();
      setVersion(fx.root.path, '0.1.0');
      expect(
        File('${fx.root.path}/packages/core_pkg/CHANGELOG.md')
            .readAsStringSync(),
        before,
      );
    });

    test('sets the production version back from a beta', () {
      setVersion(fx.root.path, '0.1.0-beta.1');
      setVersion(fx.root.path, '0.1.0');
      expect(checkTree(fx.root.path, expected: '0.1.0'), isEmpty);
      expect(fx.read('socket_pkg'), contains('core_pkg: ">=0.1.0 <0.1.1"'));
    });

    test('is idempotent', () {
      setVersion(fx.root.path, '0.1.0-beta.2');
      final once = fx.snapshot();
      setVersion(fx.root.path, '0.1.0-beta.2');
      expect(fx.snapshot(), once);
    });

    test('refuses a version that is not X.Y.Z or X.Y.Z-beta.N', () {
      for (final bad in [
        '',
        '1.0',
        'v0.1.0',
        '0.1.0 ',
        '0.1.0-rc.1',
        '0.1.0-beta',
        '0.1.0-beta.0',
        '0.1.0-beta.01',
        '0.1.0-beta.1.2',
        '0.1.0+1',
        '0.1.0-beta.1+1',
        '00.1.0',
        '0.1.0-beta.-1',
      ]) {
        expect(
          () => setVersion(fx.root.path, bad),
          throwsA(isA<ReleaseTreeException>()),
          reason: 'version "$bad"',
        );
      }
    });

    test('refuses a version whose release is not the VERSION file', () {
      expect(
        () => setVersion(fx.root.path, '0.2.0-beta.1'),
        throwsA(
          isA<ReleaseTreeException>().having(
            (e) => e.problems.join('\n'),
            'problems',
            contains('VERSION'),
          ),
        ),
      );
    });

    test('refuses an inconsistent tree and writes nothing', () {
      fx.replace('socket_pkg', '">=0.1.0 <0.1.1"', '^0.1.0');
      final before = fx.snapshot();
      expect(
        () => setVersion(fx.root.path, '0.1.0-beta.1'),
        throwsA(isA<ReleaseTreeException>()),
      );
      expect(fx.snapshot(), before);
    });
  });

  group('bump', () {
    void headings(String release) {
      for (final name in ['core_pkg', 'socket_pkg', 'gen_pkg']) {
        final file = File('${fx.root.path}/packages/$name/CHANGELOG.md');
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            '## 0.1.0',
            '## $release\n\n- New.\n\n## 0.1.0',
          ),
        );
      }
    }

    test(
      'moves the VERSION file, the versions and the constraints to the release',
      () {
        headings('0.2.0');
        bumpRelease(fx.root.path, '0.2.0');
        expect(File('${fx.root.path}/VERSION').readAsStringSync(), '0.2.0\n');
        for (final name in ['core_pkg', 'socket_pkg', 'gen_pkg']) {
          expect(fx.read(name), contains('\nversion: 0.2.0\n'));
        }
        expect(fx.read('socket_pkg'), contains('core_pkg: ">=0.2.0 <0.2.1"'));
        expect(fx.read('native_pkg'), contains('core_pkg: ">=0.2.0 <0.2.1"'));
        expect(checkTree(fx.root.path, expected: '0.2.0'), isEmpty);
        setVersion(fx.root.path, '0.2.0-beta.1');
      },
    );

    test('refuses a release whose changelog headings are missing and writes nothing', () {
      final before = fx.snapshot();
      expect(
        () => bumpRelease(fx.root.path, '0.2.0'),
        throwsA(
          isA<ReleaseTreeException>().having(
            (e) => e.problems.join('\n'),
            'problems',
            contains('CHANGELOG'),
          ),
        ),
      );
      expect(fx.snapshot(), before);
    });

    test('refuses what is not X.Y.Z', () {
      headings('0.2.0');
      for (final bad in ['', '0.2', '0.2.0-beta.1', 'v0.2.0', '0.2.0 ']) {
        expect(
          () => bumpRelease(fx.root.path, bad),
          throwsA(isA<ReleaseTreeException>()),
          reason: 'release "$bad"',
        );
      }
    });

    test('refuses an inconsistent tree', () {
      headings('0.2.0');
      fx.replace('socket_pkg', '">=0.1.0 <0.1.1"', '^0.1.0');
      expect(
        () => bumpRelease(fx.root.path, '0.2.0'),
        throwsA(isA<ReleaseTreeException>()),
      );
    });
  });

  group('publishOrder', () {
    test('lists the published directories, dependencies first', () {
      expect(publishOrder(fx.root.path), [
        'packages/core_pkg',
        'packages/gen_pkg',
        'packages/socket_pkg',
      ]);
    });
  });

  group('command line', () {
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      ['Scripts/set_version.dart', ...args, '--root', fx.root.path],
    );

    test('check exits 0 on a consistent tree', () async {
      final r = await run(['check']);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });

    test('set exits 0 and check then expects the version', () async {
      expect((await run(['set', '0.1.0-beta.4'])).exitCode, 0);
      expect((await run(['check', '0.1.0-beta.4'])).exitCode, 0);
      expect((await run(['check', '0.1.0-beta.5'])).exitCode, 1);
    });

    test('a refusal exits 1 and names the problem on stderr', () async {
      fx.replace('socket_pkg', '">=0.1.0 <0.1.1"', '^0.1.0');
      final r = await run(['set', '0.1.0-beta.4']);
      expect(r.exitCode, 1);
      expect('${r.stderr}', contains('socket_pkg'));
    });

    test(
      'bump exits 1 while a changelog lacks the heading, 64 with no release',
      () async {
        expect((await run(['bump', '0.2.0'])).exitCode, 1);
        expect((await run(['bump'])).exitCode, 64);
      },
    );

    test('order prints the directories', () async {
      final r = await run(['order']);
      expect(r.exitCode, 0);
      expect('${r.stdout}'.trim().split('\n'), [
        'packages/core_pkg',
        'packages/gen_pkg',
        'packages/socket_pkg',
      ]);
    });

    test('a usage error exits 64', () async {
      expect((await run(['set'])).exitCode, 64);
      expect((await run(['publish'])).exitCode, 64);
    });
  });
}
