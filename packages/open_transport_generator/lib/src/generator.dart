// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:dart_style/dart_style.dart';

import 'catalog_model.dart';
import 'emitter.dart';
import 'finding.dart';

export 'emitter.dart' show maxGeneratedBytes;

/// The most characters of type text all the classes of one catalog may need together. The class limit bounds one class;
/// this bounds the catalog, so no catalog that passes both takes minutes before the generator says so.
const int maxCatalogTypeText = 1024 * 1024;

/// The most characters of type text one class may need: its members' types and its base type, and for a template the
/// closed uses' arguments and the member types of each use. The generator writes every long type once, as an alias, but
/// the helpers and the copy of each member still grow with it; a class beyond the limit is refused before anything is
/// written, so the formatter's time stays bounded by what the limit allows.
const int maxClassTypeText = 8192;

/// The text of every generated file of [catalog], formatted as `dart format` does, keyed by the file name relative
/// to the output folder in a fixed order. The same catalog and library name always give the same text.
///
/// With [typesLibrary], the package URI of a library that already holds every type of the catalog, the files hold the
/// codecs, the clients and the barrel only: no type declaration, no `dart_mappable` part and no mapper hook. A flags
/// type of the library needs the entry `T.fromBits(int)` and the getter `int get bits` (the README names them).
///
/// Throws a [CatalogRefusal] when the catalog cannot be generated: two derived names collide, the output would exceed
/// [maxGeneratedBytes] (the generator stops as soon as it passes the limit), a class needs more than [maxClassTypeText]
/// characters of type text, the catalog more than [maxCatalogTypeText], or a file does not format (a defect of the generator, reported with the file and the
/// formatter's message and never as a crash).
Map<String, String> generateCatalog(
  Catalog catalog, {
  required String library,
  String? typesLibrary,
}) {
  _requireTypeBudget(catalog);
  final Map<String, String> sources;
  try {
    sources = emitSources(
      catalog,
      library: library,
      typesLibrary: typesLibrary,
    );
  } on StateError catch (e) {
    throw CatalogRefusal([Finding('generator-failure', '', e.message)]);
  }
  final bytes = sources.values.fold<int>(0, (sum, text) => sum + text.length);
  if (bytes > maxGeneratedBytes) {
    throw CatalogRefusal([
      Finding(
        'output-too-large',
        '',
        'the generated source would be $bytes bytes, more than the limit of $maxGeneratedBytes bytes',
      ),
    ]);
  }
  final formatter = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  );
  final files = <String, String>{};
  for (final entry in sources.entries) {
    try {
      files[entry.key] = formatter.format(entry.value, uri: entry.key);
    } on FormatterException catch (e) {
      throw CatalogRefusal([
        Finding(
          'generator-failure',
          '',
          '${entry.key} could not be formatted: ${e.message()}',
        ),
      ]);
    }
  }
  return files;
}

/// Refuses a class whose type text exceeds [maxClassTypeText], or the first class that takes the catalog past
/// [maxCatalogTypeText], at the pointer of its type entry, before any source is written.
void _requireTypeBudget(Catalog catalog) {
  var catalogTotal = 0;
  int textOf(Iterable<TypeRef> types) =>
      types.fold(0, (sum, t) => sum + t.toString().length);
  for (final t in catalog.types) {
    final int total;
    switch (t) {
      case EnumDecl():
        continue;
      case UnionDecl():
        total = textOf(t.members.map((m) => m.type));
      case ObjectDecl():
        final parent = t.parent;
        final own = textOf(t.members.map((m) => m.type));
        final uses = t.parameters.isEmpty
            ? const [<TypeRef>[]]
            : [
                for (final u in catalog.closedUses)
                  if (u.name == t.name) u.args,
              ];
        total =
            (t.parameters.isEmpty ? 0 : own) +
            (parent?.toString().length ?? 0) +
            (t.parameters.isEmpty ? 0 : textOf(uses.expand((a) => a))) +
            textOf([
              for (final args in uses)
                for (final m in catalog.wireMembers(t.name, args)) m.type,
            ]);
    }
    catalogTotal += total;
    if (catalogTotal > maxCatalogTypeText) {
      throw CatalogRefusal([
        Finding(
          'catalog-too-complex',
          t.path,
          'the types of the catalog need more than $maxCatalogTypeText characters of type text together, '
              'more than its limit, at ${t.name}',
        ),
      ]);
    }
    if (total > maxClassTypeText) {
      throw CatalogRefusal([
        Finding(
          'class-too-complex',
          t.path,
          '${t.name} needs $total characters of type text, more than the limit of $maxClassTypeText; '
              'name a nested type as a type of its own',
        ),
      ]);
    }
  }
}

/// The first line of every generated file; the generator removes files of its own output by it and no others.
const String generatedMarker = '// GENERATED CODE - DO NOT EDIT BY HAND.';
