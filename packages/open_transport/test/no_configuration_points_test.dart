// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Design lock D1, D5: the public surface has no option, resolver, converter, naming policy, context,
/// switch or callback that can alter a wire form. The test resolves `lib/open_transport.dart` with the
/// analyzer and walks every exported type, so a new public member is checked the day it is written.
@TestOn('vm')
library;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Words that name a configuration point; no public name may contain one.
const List<String> _banned = [
  'option',
  'resolver',
  'converter',
  'naming',
  'policy',
  'setting',
  'config',
  'lenient',
  'flexible',
  'formatter',
  'profile',
  'strictness',
];

Future<LibraryElement> _publicLibrary() async {
  // The analyzer accepts only an absolute, normalized path; `absolute` alone joins with the platform
  // separator and a `/` of the literal, which Windows leaves mixed.
  final path = p.normalize(p.absolute('lib', 'open_transport.dart'));
  final collection = AnalysisContextCollection(includedPaths: [path]);
  final result = await collection
      .contextFor(path)
      .currentSession
      .getResolvedLibrary(path);
  return (result as ResolvedLibraryResult).element;
}

/// Every public name the library exports, with the parameters of the executables it declares.
Future<({List<String> names, List<String> callbacks, List<String> mutable})>
_surface() async {
  final library = await _publicLibrary();
  final names = <String>[];
  final callbacks = <String>[];
  final mutable = <String>[];

  void visitExecutable(String owner, ExecutableElement executable) {
    final name = executable.name;
    if (name == null || name.startsWith('_')) {
      return;
    }
    names.add('$owner.$name');
    for (final parameter in executable.formalParameters) {
      final parameterName = parameter.name;
      if (parameterName != null) {
        names.add('$owner.$name($parameterName)');
      }
      if (parameter.type is FunctionType) {
        callbacks.add('$owner.$name($parameterName)');
      }
    }
  }

  for (final entry in library.exportNamespace.definedNames2.entries) {
    final element = entry.value;
    names.add(entry.key);
    if (element is InterfaceElement) {
      for (final constructor in element.constructors) {
        visitExecutable(entry.key, constructor);
      }
      for (final method in [
        ...element.methods,
        ...element.getters,
        ...element.setters,
      ]) {
        visitExecutable(entry.key, method);
        if (method is SetterElement && !(method.name ?? '_').startsWith('_')) {
          mutable.add('${entry.key}.${method.name}');
        }
      }
    } else if (element is TopLevelFunctionElement) {
      visitExecutable('', element);
    }
  }
  return (names: names, callbacks: callbacks, mutable: mutable);
}

void main() {
  test('PublicSurfaceHasNoOptions', () async {
    final surface = await _surface();
    expect(surface.names, isNotEmpty);
    final offenders = [
      for (final name in surface.names)
        for (final word in _banned)
          if (name.toLowerCase().contains(word)) '$name ($word)',
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'a public name suggests a configuration point',
    );
  });

  test('no public member takes a callback and none can be assigned', () async {
    final surface = await _surface();
    expect(
      surface.callbacks,
      isEmpty,
      reason: 'a callback parameter can alter a wire form',
    );
    expect(
      surface.mutable,
      isEmpty,
      reason: 'a public mutable member is a switch',
    );
  });

  test('the exported names are exactly the intended surface', () async {
    final library = await _publicLibrary();
    expect(library.exportNamespace.definedNames2.keys.toList()..sort(), [
      'DateTimeToWire',
      'Decimal128',
      'Decimal32',
      'Decimal64',
      'DecimalRounding',
      'Float128',
      'Float16',
      'Float32',
      'Int128',
      'JsonArray',
      'JsonBoolean',
      'JsonInteger',
      'JsonNull',
      'JsonNumber',
      'JsonNumberReader',
      'JsonObject',
      'JsonReader',
      'JsonString',
      'JsonValue',
      'JsonWriter',
      'LocalDate',
      'LocalDateToDart',
      'LocalTime',
      'MapKeyOrder',
      'MessagePackReader',
      'MessagePackWriter',
      'OffsetDateTime',
      'OffsetDateTimeToDart',
      'Uint128',
      'Uint64',
      'UriValue',
      'WireDuration',
      'WireEnums',
      'WireException',
      'WireReason',
      'ensureExactIntegers',
    ]);
  });
}
