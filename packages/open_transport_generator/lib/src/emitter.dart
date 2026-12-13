// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'catalog_model.dart';
import 'catalog_reader.dart' show reservedTypeNames;
import 'client_emitter.dart';
import 'dart_names.dart';
import 'finding.dart';
import 'text_safety.dart';
import 'wire_calls.dart';

/// The most characters of source the generator writes for one catalog before it formats them. It stops as soon as the
/// total passes this: nothing real comes near it, and the formatter's time and memory grow with the text.
const int maxGeneratedBytes = 8 * 1024 * 1024;

/// The two wires a codec is generated for.
enum _Wire {
  json('Json', 'JsonWriter', 'JsonReader'),
  messagePack('MessagePack', 'MessagePackWriter', 'MessagePackReader');

  const _Wire(this.suffix, this.writerType, this.readerType);

  /// The suffix of the codec functions: `writeJson`, `readMessagePack`.
  final String suffix;
  final String writerType;
  final String readerType;
}

/// The raw (unformatted) text of every generated file of [catalog], keyed by the file name relative to the output
/// folder, in a fixed order: one file per type (a union and every type below it share one file), then the barrel
/// named `<library>.dart`. Throws a [CatalogRefusal] when two derived names collide.
///
/// With [typesLibrary] (a package URI) the types of the catalog already exist there: the files hold the codecs, the
/// clients and the barrel, name the types through `import '<typesLibrary>' show ...`, and declare no type.
Map<String, String> emitSources(
  Catalog catalog, {
  required String library,
  String? typesLibrary,
}) => _Emitter(catalog, library, typesLibrary).emitAll();

/// The Dart name of a type declaration with its type parameters: `Page<T>`.
String _declaredName(TypeDecl d) => d is ObjectDecl && d.parameters.isNotEmpty
    ? '${d.name}<${d.parameters.join(', ')}>'
    : d.name;

/// The mixin type argument list of a declaration: `<T>` or nothing.
String _typeParameters(TypeDecl d) => d is ObjectDecl && d.parameters.isNotEmpty
    ? '<${d.parameters.join(', ')}>'
    : '';

/// A name for a type expression that is part of a Dart identifier: `Int32`, `ListUuid`, `PageOfInt32`.
String _mangle(TypeRef t) => mangleType(t);

/// One codec to emit: a concrete type, a union, or one closed use of a template.
final class _Plan {
  _Plan({required this.decl, required this.args, required this.members});

  final TypeDecl decl;

  /// The type arguments of a closed use; empty for a plain type.
  final List<TypeRef> args;

  /// The wire members of the whole chain, with the arguments substituted.
  final List<WireMember> members;

  String get codecName => '${_mangle(DeclRef(decl.name, args))}Codec';

  /// The Dart type of the value: `Page<int>`, `Flat5`.
  String dartType(_Context ctx) => args.isEmpty
      ? decl.name
      : '${decl.name}<${args.map(ctx.type).join(', ')}>';
}

/// What one generated file knows while it is written: the types it refers to (for its imports), whether it uses
/// `uuid` or `bytes` (for theirs), and the helper functions of its collections.
final class _Context {
  final Set<String> referenced = {};

  /// The types whose codec class this file calls (a codec is written in the file of its type).
  final Set<String> codecs = {};
  bool usesUuid = false;
  bool usesBytes = false;
  bool usesRuntime = false;

  /// The collection type expressions that have helper functions in this file, keyed by text.
  final Map<String, TypeRef> containers = {};
  List<String> _sorted = const [];

  /// Every collection type expression that a helper function names, by text: each gets a private type alias that names
  /// only its own constructor and the alias of its item, so a signature never repeats a deeply nested type.
  final Map<String, TypeRef> aliases = {};
  List<String> _sortedAliases = const [];

  /// The member types that [wantsAlias]: their text is written once, in a chain of private aliases.
  final List<TypeRef> _longTypes = [];
  Map<String, int> _aliasIndex = const {};

  /// The collection type expressions that need a function that copies them unmodifiable: those whose items are
  /// collections themselves (a shallow copy is inline), keyed by text.
  final Map<String, TypeRef> freezers = {};
  List<String> _sortedFreezers = const [];

  /// The Dart type of [t], recording what the file needs to import.
  String type(TypeRef t) {
    _note(t);
    return _typeText(t);
  }

  void _note(TypeRef t) {
    switch (t) {
      case KindRef(:final kind):
        usesUuid |= kind == 'uuid';
        usesBytes |= kind == 'bytes';
        usesRuntime |= !const {
          'int',
          'double',
          'bool',
          'String',
          'Uint8List',
          'UuidValue',
          'Duration',
        }.contains(dartKindTypes[kind]);
      case ListRef(:final item):
        _note(item);
      case MapRef(:final value, :final uuidKey):
        usesUuid |= uuidKey;
        _note(value);
      case NullableRef(:final item):
        _note(item);
      case DeclRef(:final name, :final args):
        referenced.add(name);
        args.forEach(_note);
      case ParamRef():
        break;
    }
  }

  /// Whether the member type [t] is named by an alias, see [_isLongMemberType].
  bool wantsAlias(TypeRef t) => _isLongMemberType(t);

  /// Registers the aliases of [t] and of every collection and closed generic it nests, when [t] [wantsAlias].
  void registerLong(TypeRef t) {
    if (wantsAlias(t)) {
      _longTypes.add(t);
    }
  }

  /// Registers the collections of [t] (innermost first) so each gets a helper function.
  void register(TypeRef t) {
    switch (t) {
      case ListRef(:final item):
        register(item);
        containers[t.toString()] = t;
      case MapRef(:final value):
        register(value);
        containers[t.toString()] = t;
      case NullableRef(:final item):
        register(item);
      case DeclRef() || KindRef() || ParamRef():
        break;
    }
  }

  /// Registers the collections of [t] that need a function to be copied unmodifiable (innermost first).
  void registerFreeze(TypeRef t) {
    switch (t) {
      case ListRef(:final item):
        registerFreeze(item);
        if (needsFreeze(item) && !_mentionsParameter(t)) {
          freezers[t.toString()] = t;
        }
      case MapRef(:final value):
        registerFreeze(value);
        if (needsFreeze(value) && !_mentionsParameter(t)) {
          freezers[t.toString()] = t;
        }
      case NullableRef(:final item):
        registerFreeze(item);
      case DeclRef() || KindRef() || ParamRef():
        break;
    }
  }

  /// Fixes the order of the helper functions: ascending by text.
  void seal() {
    _sorted = containers.keys.toList()..sort();
    _sortedFreezers = freezers.keys.toList()..sort();
    void alias(TypeRef t) {
      switch (t) {
        case ListRef(:final item):
          alias(item);
          aliases[t.toString()] = t;
        case MapRef(:final value):
          alias(value);
          aliases[t.toString()] = t;
        case NullableRef(:final item):
          alias(item);
        case DeclRef() || KindRef() || ParamRef():
          break;
      }
    }

    void aliasDeep(TypeRef t) {
      switch (t) {
        case ListRef(:final item):
          aliasDeep(item);
          aliases[t.toString()] = t;
        case MapRef(:final value):
          aliasDeep(value);
          aliases[t.toString()] = t;
        case NullableRef(:final item):
          aliasDeep(item);
        case DeclRef(:final args) when args.isNotEmpty:
          args.forEach(aliasDeep);
          aliases[t.toString()] = t;
        case DeclRef() || KindRef() || ParamRef():
          break;
      }
    }

    containers.values.forEach(alias);
    freezers.values.forEach(alias);
    _longTypes.forEach(aliasDeep);
    _sortedAliases = aliases.keys.toList()..sort();
    _aliasIndex = {
      for (var i = 0; i < _sortedAliases.length; i++) _sortedAliases[i]: i,
    };
  }

  /// The type of [t] as a helper function names it: a collection by its alias.
  String helperType(TypeRef t) => switch (t) {
    ListRef() || MapRef() => '_C${_aliasIndex[t.toString()]}',
    DeclRef(:final args)
        when args.isNotEmpty && aliases.containsKey(t.toString()) =>
      '_C${_aliasIndex[t.toString()]}',
    NullableRef(:final item) => '${helperType(item)}?',
    _ => type(t),
  };

  /// The type of [t] inside a constructor body: a long type by its private alias.
  String bodyType(TypeRef t) => wantsAlias(t) ? helperType(t) : type(t);

  /// The type aliases, each defined by one constructor and the alias of its item.
  String aliasDefinitions() {
    final out = StringBuffer();
    for (final t in _sortedAliases.map((k) => aliases[k]!)) {
      if (t case DeclRef(:final name)) {
        referenced.add(name);
      }
      if (t case MapRef(:final uuidKey) when uuidKey) {
        usesUuid = true;
      }
      final body = switch (t) {
        ListRef(:final item) => 'List<${helperType(item)}>',
        MapRef(:final value, :final uuidKey) =>
          'Map<${uuidKey ? 'UuidValue' : 'String'}, ${helperType(value)}>',
        DeclRef(:final name, :final args) =>
          '$name<${args.map(helperType).join(', ')}>',
        _ => throw StateError('not an alias: $t'),
      };
      out.writeln('typedef ${helperType(t)} = $body;');
    }
    return out.toString();
  }

  List<TypeRef> get sealedFreezers => [
    for (final key in _sortedFreezers) freezers[key]!,
  ];

  /// The Dart expression that holds the value [expr] of [t] unmodifiable, all the way down: a collection is copied into
  /// an unmodifiable one and `bytes` into an unmodifiable view of a copy. A type argument is never a collection, so
  /// nothing here has to reach into one.
  String freeze(TypeRef t, String expr, [int depth = 0]) {
    if (!needsFreeze(t)) {
      return expr;
    }
    switch (t) {
      case NullableRef(:final item):
        return 'switch ($expr) { null => null, final n$depth => ${freeze(item, 'n$depth', depth + 1)} }';
      case KindRef():
        return 'Uint8List.fromList($expr).asUnmodifiableView()';
      case ListRef(:final item):
        return needsFreeze(item)
            ? (_mentionsParameter(t)
                  ? 'List<${type(item)}>.unmodifiable([for (final e$depth in $expr) ${freeze(item, 'e$depth', depth + 1)}])'
                  : '_freeze${_sortedFreezers.indexOf(t.toString())}($expr)')
            : 'List<${bodyType(item)}>.unmodifiable($expr)';
      case MapRef(:final value, :final uuidKey):
        final key = uuidKey ? 'UuidValue' : 'String';
        return needsFreeze(value)
            ? (_mentionsParameter(t)
                  ? 'Map<$key, ${type(value)}>.unmodifiable({for (final e$depth in $expr.entries) e$depth.key: ${freeze(value, 'e$depth.value', depth + 1)}})'
                  : '_freeze${_sortedFreezers.indexOf(t.toString())}($expr)')
            : 'Map<$key, ${bodyType(value)}>.unmodifiable($expr)';
      case DeclRef() || ParamRef():
        return expr;
    }
  }

  int indexOf(TypeRef t) => _sorted.indexOf(t.toString());

  List<TypeRef> get sealedContainers => [
    for (final key in _sorted) containers[key]!,
  ];
}

/// Whether [t] mentions a type parameter of the enclosing template.
bool _mentionsParameter(TypeRef t) => switch (t) {
  ParamRef() => true,
  ListRef(:final item) => _mentionsParameter(item),
  MapRef(:final value) => _mentionsParameter(value),
  NullableRef(:final item) => _mentionsParameter(item),
  DeclRef(:final args) => args.any(_mentionsParameter),
  KindRef() => false,
};

/// The Dart type of [t], without recording anything.
String _typeText(TypeRef t) => dartTypeOf(t);

/// A member type written longer than this many characters is named by an alias, so that its text is written once: the
/// formatter's time grows steeply with the length of one line of nested type arguments.
const int _aliasAbove = 80;

/// Whether the member type [t] is long and mentions no type parameter (an alias has none).
bool _isLongMemberType(TypeRef t) =>
    !_mentionsParameter(t) && _typeText(t).length > _aliasAbove;

/// The name of the codec class of a type or of one closed use of a template: `Flat5Codec`, `PageOfInt32Codec`.
String _codecName(DeclRef use) => '${_mangle(use)}Codec';

final class _Emitter {
  _Emitter(this.catalog, this.library, this.typesLibrary);

  /// The public alias of each long member type, by the pointer of the member (see `_nameMemberAliases`).
  final Map<String, String> _aliasNames = {};

  /// The characters of source written so far, over all files: the generator stops when it passes [maxGeneratedBytes].
  int _written = 0;

  /// Counts [piece] of source and refuses the catalog as soon as the total is past [maxGeneratedBytes].
  String _count(String piece) {
    _written += piece.length;
    if (_written > maxGeneratedBytes) {
      throw CatalogRefusal([
        Finding(
          'output-too-large',
          '',
          'the generated source is more than the limit of $maxGeneratedBytes bytes '
              '(the generator stopped after $_written bytes)',
        ),
      ]);
    }
    return piece;
  }

  final Catalog catalog;
  final String library;

  /// The package URI of the library that already holds the types, or null when this run writes them.
  final String? typesLibrary;

  /// The union that each type has in its chain, or null.
  late final Map<String, String> _familyRoot = _computeFamilies();

  /// The names of the union cases.
  late final Set<String> _caseTypes = {
    for (final t in catalog.types)
      if (t is UnionDecl)
        for (final c in t.cases) c.type,
  };

  Map<String, String> _computeFamilies() {
    final roots = <String, String>{};
    for (final t in catalog.types) {
      if (t is UnionDecl) {
        roots[t.name] = t.name;
      }
    }
    for (final t in catalog.types) {
      if (t is! ObjectDecl) {
        continue;
      }
      var current = t;
      while (true) {
        final parent = current.parent;
        if (parent == null) {
          break;
        }
        final parentDecl = catalog.type(parent.name);
        if (parentDecl is UnionDecl) {
          roots[t.name] = parentDecl.name;
          break;
        }
        if (parentDecl is! ObjectDecl) {
          break;
        }
        current = parentDecl;
      }
    }
    return roots;
  }

  /// The file (without extension) that holds a type.
  String _fileOf(String typeName) =>
      snakeCase(_familyRoot[typeName] ?? typeName);

  /// A name that is no legal Dart identifier never reaches here: the reader refuses it. A catalog built by hand that
  /// carries one is a programming error, and the generator fails loudly instead of writing code that does not compile.
  void _requireIdentifiers() {
    for (final t in catalog.types) {
      final names = switch (t) {
        ObjectDecl() => [for (final m in t.members) m.name],
        UnionDecl() => [for (final m in t.members) m.name],
        EnumDecl() => [for (final v in t.values) lowerFirst(v.name)],
      };
      for (final name in [...names, if (t.name == 'Function') t.name]) {
        if (dartReservedMemberNames.contains(name) || name == 'Function') {
          throw StateError(
            '${t.name}: "$name" is a reserved word of Dart and cannot be generated as an identifier',
          );
        }
      }
    }
  }

  /// The names of the codec classes (a type's `<Name>Codec`, a closed use's `PageOfInt32Codec`) and of the types are one
  /// namespace of the generated library: two that are equal are refused, as the reader refuses the collisions it can see.
  void _requireDistinctNames() {
    final owners = <String, String>{
      for (final t in catalog.types) t.name: t.name,
      for (final t in catalog.types)
        for (final suffix in generatedNameSuffixes) '${t.name}$suffix': t.name,
    };
    void claim(String name, TypeDecl owner, String identity) {
      final other = owners[name];
      if (other != null && other != identity) {
        throw CatalogRefusal([
          Finding(
            'generated-name-collision',
            pointer(owner.path, 'name'),
            'the generated name $name of $identity is also the name of $other',
          ),
        ]);
      }
      owners[name] = identity;
    }

    for (final t in catalog.types) {
      if (t is ObjectDecl && t.isAbstract) {
        continue;
      }
      if (t is ObjectDecl && t.parameters.isNotEmpty) {
        for (final use in catalog.closedUses.where((u) => u.name == t.name)) {
          claim('${_mangle(use)}Codec', t, '$use');
        }
      } else {
        claim('${t.name}Codec', t, t.name);
      }
    }
    claimClientNames(catalog, library, owners);
    checkClientEmission(catalog);
    _nameMemberAliases({
      ...owners.keys,
      ...reservedTypeNames,
      ...generatedLibraryNames,
      ...dartCoreTypeNames,
      ...dartKindTypes.values,
      for (final t in catalog.types)
        if (t is ObjectDecl) ...t.parameters,
    });
  }

  /// Names the public alias of every long member type, by type name and then by member position (the arrays of the
  /// catalog are unordered, so no name depends on where an entry sits): `<Type><Member>`, and when that name is taken
  /// (by a type of the catalog, a name derived for one, a codec, a reserved or runtime name, a core type, a type parameter
  /// of the class or an alias named before) `<Type><Member>Type`, then `<Type><Member>Type2`, `Type3`, and so on. The
  /// names are claimed after every type and codec, so an alias never moves a name of the catalog.
  void _nameMemberAliases(Set<String> taken) {
    final types = [...catalog.types]..sort((a, b) => a.name.compareTo(b.name));
    for (final t in types) {
      final parameters = t is ObjectDecl ? t.parameters : const <String>[];
      for (final m in [
        ...switch (t) {
          ObjectDecl() => t.members,
          UnionDecl() => t.members,
          EnumDecl() => const <MemberDecl>[],
        },
      ]..sort((a, b) => a.position.compareTo(b.position))) {
        if (!_isLongMemberType(m.type)) {
          continue;
        }
        final base = '${t.name}${upperFirst(m.name)}';
        var name = base;
        for (
          var n = 1;
          taken.contains(name) || parameters.contains(name);
          n++
        ) {
          name = n == 1 ? '${base}Type' : '${base}Type$n';
        }
        taken.add(name);
        _aliasNames[m.path] = name;
      }
    }
  }

  /// Whether the generator writes a codec (or an enum codec) for [t].
  bool _hasCodec(TypeDecl t) => switch (t) {
    EnumDecl() || UnionDecl() => true,
    ObjectDecl() =>
      !t.isAbstract &&
          (t.parameters.isEmpty ||
              catalog.closedUses.any((u) => u.name == t.name)),
  };

  Map<String, String> emitAll() {
    _requireIdentifiers();
    _requireDistinctNames();
    final groups = <String, List<TypeDecl>>{};
    final fileOf = <String, String>{};
    // The types of a file (a union and its family share one) are written by name: the catalog does not order them.
    for (final t in [
      ...catalog.types,
    ]..sort((a, b) => a.name.compareTo(b.name))) {
      final file = _fileOf(t.name);
      fileOf[t.name] = file;
      groups.putIfAbsent(file, () => []).add(t);
    }
    final files = <String, String>{};
    for (final file in groups.keys.toList()..sort()) {
      // An abstract type, and a template no closed use names, has no codec: against existing types its file would be empty.
      if (typesLibrary != null && !groups[file]!.any(_hasCodec)) {
        continue;
      }
      files['$file.dart'] = _emitFile(file, groups[file]!, fileOf);
    }
    final clients = emitClients(
      catalog,
      library: library,
      header: _header,
      fileOf: _fileOf,
      typesLibrary: typesLibrary,
    );
    for (final name in clients.keys.toList()..sort()) {
      files[name] = clients[name]!;
    }
    if (files.containsKey('$library.dart')) {
      final clash = catalog.types.firstWhere(
        (t) => snakeCase(t.name) == library || _fileOf(t.name) == library,
      );
      throw CatalogRefusal([
        Finding(
          'generated-name-collision',
          pointer(clash.path, 'name'),
          'the file ${clash.name} is generated into, $library.dart, is the barrel of the config key "library"',
        ),
      ]);
    }
    final barrel = files.keys.toList()..sort();
    if (typesLibrary == null &&
        catalog.types.any((t) => t is ObjectDecl || t is UnionDecl)) {
      files['serialization_refused.dart'] = _refusedHook();
    }
    files['$library.dart'] = _barrel(barrel);
    return files;
  }

  String _header() =>
      '''
// GENERATED CODE - DO NOT EDIT BY HAND.
//
// Generated by open_transport_generator from the OpenTransport catalog "${visible(catalog.title)}"
// (API version ${catalog.apiVersion}, catalog format ${catalog.format}). Change the catalog and
// run the generator again; every edit to this file is lost on the next run.
//
// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
''';

  /// The hook of every generated class. `dart_mappable` could encode and decode a DTO in a form of its own, a second wire
  /// form and a reader that accepts what the strict reader refuses; a DTO has the strict codecs and nothing else, so
  /// every encode and decode through the mapper throws, while `copyWith`, `==`, `hashCode` and `toString` never use it.
  String _refusedHook() =>
      '''
${_header()}
import 'package:dart_mappable/dart_mappable.dart';

/// Refuses every encode and decode that `dart_mappable` would do for a generated class.
///
/// A generated class has one wire form, the strict codecs next to it (design lock D1 and D8); this hook makes the
/// mapper of the class unable to write it in another form or to build it from one.
final class SerializationRefused extends MappingHook {
  /// Creates the hook.
  const SerializationRefused();

  @override
  Object? beforeDecode(Object? value) => throw UnsupportedError(
    'a generated DTO is read by its Codec only, never by dart_mappable',
  );

  @override
  Object? beforeEncode(Object? value) => throw UnsupportedError(
    'a generated DTO is written by its Codec only, never by dart_mappable',
  );
}
''';

  String _barrel(List<String> files) {
    final out = StringBuffer(_header())
      ..writeln()
      ..writeln(
        typesLibrary == null
            ? '/// The generated types, codecs and session clients of the catalog.'
            : '/// The generated codecs and session clients of the catalog; its types are in `$typesLibrary`.',
      )
      ..writeln('library;')
      ..writeln();
    for (final f in files) {
      out.writeln("export '$f';");
    }
    return out.toString();
  }

  // ---- one file ----

  String _emitFile(
    String file,
    List<TypeDecl> types,
    Map<String, String> fileOf,
  ) {
    final ctx = _Context();
    final plans = <_Plan>[];
    final plansOf = <String, List<_Plan>>{};
    for (final t in types) {
      final list = plansOf[t.name] = [];
      switch (t) {
        case ObjectDecl():
          if (t.isAbstract) {
            break;
          }
          if (t.parameters.isEmpty) {
            list.add(
              _Plan(
                decl: t,
                args: const [],
                members: catalog.wireMembers(t.name),
              ),
            );
          } else {
            for (final use in catalog.closedUses.where(
              (u) => u.name == t.name,
            )) {
              list.add(
                _Plan(
                  decl: t,
                  args: use.args,
                  members: catalog.wireMembers(t.name, use.args),
                ),
              );
            }
          }
        case UnionDecl():
          list.add(
            _Plan(
              decl: t,
              args: const [],
              members: catalog.wireMembers(t.name),
            ),
          );
        case EnumDecl():
          break;
      }
      plans.addAll(list);
    }
    // The collections of every member type, so each gets one helper function per wire.
    for (final p in plans) {
      for (final m in p.members) {
        ctx.register(m.type);
      }
    }
    // The copy of a collection and the alias of a long member type belong to the class the generator writes.
    for (final t in typesLibrary == null ? types : const <TypeDecl>[]) {
      for (final m in switch (t) {
        ObjectDecl() => t.members,
        UnionDecl() => t.members,
        EnumDecl() => const <MemberDecl>[],
      }) {
        ctx
          ..registerFreeze(m.type)
          ..registerLong(m.type);
      }
    }
    ctx.seal();
    final body = StringBuffer();
    for (final t in types) {
      switch (t) {
        case EnumDecl():
          if (typesLibrary == null) {
            body.write(t.isFlags ? _flags(t, ctx) : _enum(t, ctx));
          }
          body.write(_enumCodec(t, ctx));
        case ObjectDecl() || UnionDecl():
          if (typesLibrary == null) {
            body.write(_count(_dto(t, ctx)));
          }
          for (final p in plansOf[t.name]!) {
            body.write(_count(_codec(p, ctx)));
          }
      }
    }
    final helpers = StringBuffer(_count(ctx.aliasDefinitions()));
    if (helpers.isNotEmpty) {
      helpers.writeln();
    }
    for (final c in ctx.sealedContainers) {
      helpers.write(_count(_helpers(c, ctx)));
    }
    for (final c in ctx.sealedFreezers) {
      helpers.write(_count(_freezeHelper(c, ctx)));
    }
    final existing = typesLibrary;
    final hasMappable =
        existing == null && types.any((t) => t is ObjectDecl || t is UnionDecl);
    // Against existing types a file names the types of its codecs and of everything they mention, by `show`, so a name
    // of the library that the file does not use cannot clash with one of the generated or runtime imports.
    final typeNames = existing == null
        ? const <String>[]
        : ({
            ...ctx.referenced,
            for (final p in plans) p.decl.name,
            for (final t in types)
              if (t is EnumDecl) t.name,
          }.toList()..sort());
    final imports = <String>[
      if (ctx.usesBytes) "import 'dart:typed_data';",
      ...[
        if (hasMappable) "import 'package:dart_mappable/dart_mappable.dart';",
        if (ctx.usesRuntime ||
            plans.isNotEmpty ||
            types.any((t) => t is EnumDecl))
          "import 'package:open_transport/open_transport.dart';",
        if (ctx.usesUuid) "import 'package:uuid/uuid_value.dart';",
        if (existing != null)
          "import '$existing' show ${typeNames.join(', ')};",
      ]..sort(),
      for (final other in {
        for (final name in existing == null ? ctx.referenced : ctx.codecs)
          fileOf[name]!,
        if (hasMappable) 'serialization_refused',
      }.where((f) => f != file).toList()..sort())
        "import '$other.dart';",
    ];
    final out = StringBuffer(_header())..writeln();
    imports.forEach(out.writeln);
    out.writeln();
    if (hasMappable) {
      out
        ..writeln("part '$file.mapper.dart';")
        ..writeln();
    }
    out
      ..write(body)
      ..write(helpers);
    return out.toString();
  }

  // ---- docs ----

  /// A doc comment of [text]; [obsolete] is the catalog's obsolescence message. Catalog text is escaped ([user]) so a
  /// bracket in it is no doc reference.
  String _doc(
    String indent,
    String text, {
    String? obsolete,
    bool user = false,
  }) {
    String escape(String l) => user ? docEscape(l) : l;
    final lines = [
      ...linesOf(text).map(escape),
      if (obsolete != null) ...[
        '',
        'Obsolete: ${escape(linesOf(obsolete).join(' '))}',
      ],
    ];
    return '${[for (final l in lines) l.isEmpty ? '$indent///' : '$indent/// $l'].join('\n')}\n';
  }

  String _typeDoc(TypeDecl d, String fallback) => _doc(
    '',
    d.description ?? fallback,
    obsolete: d.obsolete,
    user: d.description != null || d.obsolete != null,
  );

  // ---- enums and flags ----

  String _enum(EnumDecl d, _Context ctx) {
    final out = StringBuffer(
      _typeDoc(
        d,
        'The enum `${d.name}`: its wire form is the integer of `${d.underlying}`.',
      ),
    )..writeln('enum ${d.name} {');
    for (var i = 0; i < d.values.length; i++) {
      final v = d.values[i];
      out
        ..write(
          _doc(
            '  ',
            v.description ?? 'The value ${v.value}.',
            obsolete: v.obsolete,
            user: true,
          ),
        )
        ..writeln(
          '  ${lowerFirst(v.name)}${i == d.values.length - 1 ? ';' : ','}',
        );
    }
    out.writeln('}\n');
    return out.toString();
  }

  String _flags(EnumDecl d, _Context ctx) {
    final out =
        StringBuffer(
            _typeDoc(
              d,
              'The flags type `${d.name}`: its wire form is the integer of `${d.underlying}`, with only declared bits.',
            ),
          )
          ..writeln('extension type const ${d.name}._(int _bits) {')
          // The one public way to build a value from an integer: first, as a constructor goes before the constants.
          ..write(
            _doc(
              '  ',
              'The value of the wire integer [bits], the same integer the getter [${d.name}.bits] returns (a `uint64` kind is its 64-bit pattern); '
                  'the one way to build a value from an integer (a cast with `as` is not, and the codec writer refuses its result when it has an undeclared bit). Throws a '
                  '[WireException] with the reason `flags-mask` for a bit outside the declared bits, so no value built here has an '
                  'undeclared bit. The codec refuses such an integer on the wire before it calls this.',
            ),
          )
          ..writeln('  factory ${d.name}.fromBits(int bits) {')
          ..writeln('    if (bits & ~_mask != 0) {')
          ..writeln('      throw WireException(')
          ..writeln('        WireReason.flagsMask,')
          ..writeln(
            "        '\$bits has a bit outside the declared bits of ${d.name}',",
          )
          ..writeln('      );')
          ..writeln('    }')
          ..writeln('    return ${d.name}._(bits);')
          ..writeln('  }')
          ..writeln();
    for (final v in d.values) {
      out
        ..write(
          _doc(
            '  ',
            v.description ?? 'The bit mask ${v.value}.',
            obsolete: v.obsolete,
            user: true,
          ),
        )
        ..writeln(
          '  static const ${d.name} ${lowerFirst(v.name)} = ${d.name}._(${intLiteral(v.value)});',
        );
    }
    final names = {for (final v in d.values) lowerFirst(v.name)};
    final mask = d.values.fold(BigInt.zero, (sum, v) => sum | v.value);
    final type = d.name;
    // `none` and `all` are the catalog's own when it declares members of those names.
    if (!names.contains('none')) {
      out
        ..write(_doc('  ', 'The empty set: no bit.'))
        ..writeln('  static const $type none = $type._(0);');
    }
    if (!names.contains('all')) {
      out
        ..write(_doc('  ', 'Every declared bit.'))
        ..writeln('  static const $type all = $type._(${intLiteral(mask)});');
    }
    out
      ..write(
        _doc(
          '  ',
          'The declared bits together: the complement stays inside them, so no value has an undeclared bit.',
        ),
      )
      ..writeln('  static const int _mask = ${intLiteral(mask)};')
      ..writeln()
      ..writeln(
        '  static const List<($type, String)> _declared = [${[for (final v in d.values)
          if (v.value != BigInt.zero) '(${lowerFirst(v.name)}, ${dartString(lowerFirst(v.name))})'].join(', ')}];',
      )
      ..writeln()
      ..write(
        _doc(
          '  ',
          'The integer of the wire form, read only: [$type.fromBits] is the way back.',
        ),
      )
      ..writeln('  int get bits => _bits;')
      ..writeln()
      ..write(_doc('  ', 'Whether no bit is set.'))
      ..writeln('  bool get isEmpty => _bits == 0;')
      ..writeln()
      ..write(_doc('  ', 'Whether a bit is set.'))
      ..writeln('  bool get isNotEmpty => _bits != 0;')
      ..writeln()
      ..write(_doc('  ', 'Whether every bit of [other] is set in this value.'))
      ..writeln(
        '  bool contains($type other) => _bits & other._bits == other._bits;',
      )
      ..writeln()
      ..write(
        _doc('  ', 'Whether at least one bit of [other] is set in this value.'),
      )
      ..writeln('  bool containsAny($type other) => _bits & other._bits != 0;')
      ..writeln()
      ..write(
        _doc(
          '  ',
          'The declared members that are set, ascending by value; a member of value 0 is never listed.',
        ),
      )
      ..writeln(
        '  List<$type> get values => List.unmodifiable([for (final (flag, _) in _declared) if (contains(flag)) flag]);',
      )
      ..writeln()
      ..write(
        _doc(
          '  ',
          'The members that are set as text, `$type(a|b)`, or `$type(none)` when none is. An extension type cannot override `toString`.',
        ),
      )
      ..writeln(
        '  String describe() {\n'
        '    final set = [for (final (flag, name) in _declared) if (contains(flag)) name];\n'
        "    return '$type(\${set.isEmpty ? 'none' : set.join('|')})';\n"
        '  }',
      )
      ..writeln()
      ..write(_doc('  ', 'The union of this value and [other].'))
      ..writeln(
        '  $type operator |($type other) => $type._(_bits | other._bits);',
      )
      ..writeln()
      ..write(
        _doc('  ', 'The bits that this value and [other] have in common.'),
      )
      ..writeln(
        '  $type operator &($type other) => $type._(_bits & other._bits);',
      )
      ..writeln()
      ..write(
        _doc(
          '  ',
          'The bits that are set in exactly one of this value and [other].',
        ),
      )
      ..writeln(
        '  $type operator ^($type other) => $type._(_bits ^ other._bits);',
      )
      ..writeln()
      ..write(
        _doc(
          '  ',
          'The declared bits that are not set in this value: the complement within the declared mask.',
        ),
      )
      ..writeln('  $type operator ~() => $type._(~_bits & _mask);')
      ..writeln()
      ..write(_doc('  ', 'This value without the bits of [other].'))
      ..writeln(
        '  $type without($type other) => $type._(_bits & ~other._bits);',
      )
      ..writeln()
      ..write(
        _doc('  ', 'This value without the bits of [other], as [without].'),
      )
      ..writeln('  $type operator -($type other) => without(other);')
      ..writeln('}\n');
    return out.toString();
  }

  /// A named constructor parameter: `required` unless the catalog gives the member a `clientDefault`.
  /// Inherited members always forward with `super.`; freeze (unmodifiable list/map) is only the own-member form.
  String _ctorParam(
    MemberDecl m, {
    required bool inherited,
    required String Function(MemberDecl) memberType,
  }) {
    if (inherited) {
      if (!m.hasClientDefault) {
        return 'required super.${m.name}';
      }
      if (m.clientDefault == null) {
        return 'super.${m.name}';
      }
      return 'super.${m.name} = ${_clientDefaultLiteral(m)}';
    }
    if (needsFreeze(m.type)) {
      return 'required ${memberType(m)} ${m.name}';
    }
    if (m.hasClientDefault) {
      if (m.clientDefault == null) {
        return 'this.${m.name}';
      }
      return 'this.${m.name} = ${_clientDefaultLiteral(m)}';
    }
    return 'required this.${m.name}';
  }

  /// A compile-time constant of [m]'s `clientDefault` (OT-CAT-110).
  String _clientDefaultLiteral(MemberDecl m) {
    final value = m.clientDefault;
    if (value == null) {
      return 'null';
    }
    if (value is bool) {
      return value ? 'true' : 'false';
    }
    if (value is String) {
      return dartString(value);
    }
    if (value is! BigInt) {
      throw StateError(
        'clientDefault of ${m.name} is not a constant the emitter can write: $value',
      );
    }
    final core = m.type is NullableRef ? (m.type as NullableRef).item : m.type;
    if (core is DeclRef) {
      final decl = catalog.type(core.name);
      if (decl is EnumDecl) {
        for (final v in decl.values) {
          if (v.value == value) {
            return '${decl.name}.${lowerFirst(v.name)}';
          }
        }
      }
    }
    if (core is KindRef) {
      switch (core.kind) {
        case 'uint64':
          return 'const Uint64.fromBits(${intLiteral(value)})';
        case 'int128':
          return _fromParts('Int128', value);
        case 'uint128':
          return _fromParts('Uint128', value);
      }
    }
    return intLiteral(value);
  }

  /// `const Int128.fromParts(hi, lo)` / `const Uint128.fromParts(hi, lo)`: both constructors are const so a
  /// generated default can name them. The low half is the unsigned 64 bits.
  String _fromParts(String type, BigInt value) {
    final lo = value.toUnsigned(64);
    final hi = value >> 64;
    return 'const $type.fromParts(${intLiteral(hi)}, ${intLiteral(lo)})';
  }

  String _enumCodec(EnumDecl d, _Context ctx) {
    final name = d.name;
    final suffix = kindMethodSuffix(d.underlying);
    final isU64 = d.underlying == 'uint64';
    final refuses = writerRefuses(d.underlying);
    final out = StringBuffer(
      _doc('', 'The strict JSON and MessagePack codecs of [$name].'),
    )..writeln('abstract final class ${name}Codec {');
    if (d.isFlags) {
      out
        ..writeln(
          '  static const List<int> _declared = [${[for (final v in d.values) intLiteral(v.value)].join(', ')}];',
        )
        ..writeln();
    }
    for (final wire in _Wire.values) {
      const w = 'w';
      // A flags writer reads the getter once: the integer it judges is the integer it writes.
      final bits = d.isFlags ? 'bits' : null;
      final intValue = d.isFlags
          ? bits!
          : 'switch (value) { ${[for (final v in d.values) '$name.${lowerFirst(v.name)} => ${intLiteral(v.value)}'].join(', ')} }';
      final argument = isU64 ? 'Uint64.fromBits($intValue)' : intValue;
      out.write(
        _doc(
          '  ',
          'Writes [value] as ${d.isFlags ? 'flags' : 'an enum'}: the integer of `${d.underlying}`. Returns the reason of a refusal.',
        ),
      );
      final signature =
          '  static WireReason write${wire.suffix}(${wire.writerType} $w, $name value)';
      if (refuses && !d.isFlags) {
        out.writeln('$signature =>\n    $w.write$suffix($argument);');
      } else {
        out.writeln('$signature {');
        if (d.isFlags) {
          out
            ..writeln('    final $bits = value.bits;')
            ..writeln(
              '    final reason = WireEnums.checkFlags($bits, _declared);',
            )
            ..writeln('    if (reason != WireReason.none) {')
            ..writeln('      return reason;')
            ..writeln('    }');
        }
        if (refuses) {
          out.writeln('    return $w.write$suffix($argument);');
        } else {
          out
            ..writeln('    $w.write$suffix($argument);')
            ..writeln('    return WireReason.none;');
        }
        out.writeln('  }');
      }
      out
        ..writeln()
        ..write(
          _doc(
            '  ',
            'Reads ${d.isFlags ? 'flags' : 'an enum'}; null after a refusal, with the reason on the reader.',
          ),
        )
        ..writeln('  static $name? read${wire.suffix}(${wire.readerType} r) {')
        ..writeln('    final raw = r.read$suffix();')
        ..writeln('    if (raw == null) {')
        ..writeln('      return null;')
        ..writeln('    }');
      final integer = isU64 ? 'raw.bits' : 'raw';
      if (d.isFlags) {
        out
          ..writeln(
            '    final reason = WireEnums.checkFlags($integer, _declared);',
          )
          ..writeln(
            '    return reason == WireReason.none ? $name.fromBits($integer) : r.refuse(reason);',
          );
      } else {
        out
          ..writeln('    return switch ($integer) {')
          ..writeln(
            [
              for (final v in d.values)
                '      ${intLiteral(v.value, pattern: true)} => $name.${lowerFirst(v.name)},',
            ].join('\n'),
          )
          ..writeln('      _ => r.refuse(WireReason.undeclaredEnum),')
          ..writeln('    };');
      }
      out
        ..writeln('  }')
        ..writeln();
    }
    out.writeln('}\n');
    return out.toString();
  }

  // ---- DTOs ----

  bool _constCapable(TypeDecl d) {
    switch (d) {
      case ObjectDecl():
        if (d.members.any((m) => needsFreeze(m.type))) {
          return false;
        }
        final parent = d.parent;
        return parent == null || _constCapable(catalog.type(parent.name)!);
      case UnionDecl():
        return !d.members.any((m) => needsFreeze(m.type));
      case EnumDecl():
        return true;
    }
  }

  String _dto(TypeDecl d, _Context ctx) {
    final isUnion = d is UnionDecl;
    final isFamily = _familyRoot.containsKey(d.name);
    final isAbstract = d is ObjectDecl && d.isAbstract;
    final modifier = isUnion || (isAbstract && isFamily)
        ? 'sealed'
        : isAbstract
        ? 'abstract'
        : 'final';
    final parent = d is ObjectDecl ? d.parent : null;
    final members = switch (d) {
      ObjectDecl() => d.members,
      UnionDecl() => d.members,
      EnumDecl() => const <MemberDecl>[],
    };
    final own = [...members]..sort((a, b) => a.position.compareTo(b.position));
    final inherited = parent == null
        ? const <WireMember>[]
        : catalog.wireMembers(parent.name, parent.args);
    for (final m in inherited) {
      // The mapper part file mentions the types of the inherited members too.
      ctx.type(m.type);
    }
    final isConst = _constCapable(d);
    // A long member type is named by a public alias, `<Type><Member>`, so the text of the type is written once.
    final aliased = {
      for (final m in own)
        if (ctx.wantsAlias(m.type)) m.name,
    };
    String memberType(MemberDecl m) =>
        aliased.contains(m.name) ? _aliasNames[m.path]! : ctx.type(m.type);
    final hasClientDefault =
        inherited.any((m) => m.decl.hasClientDefault) ||
        own.any((m) => m.hasClientDefault);
    final out = StringBuffer();
    for (final m in own.where((m) => aliased.contains(m.name))) {
      out
        ..write(_doc('', 'The type of the member [${d.name}.${m.name}].'))
        ..writeln('typedef ${_aliasNames[m.path]} = ${ctx.helperType(m.type)};')
        ..writeln();
    }
    out
      ..write(
        _typeDoc(
          d,
          isUnion
              ? 'The union `${d.name}`: a value is one of its cases.'
              : 'The ${isAbstract ? 'base type' : 'type'} `${d.name}`.',
        ),
      )
      ..writeln('@MappableClass(')
      ..writeln('  hook: SerializationRefused(),')
      ..writeln(
        '  generateMethods: GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,',
      )
      ..writeln(')');
    final extendsClause = parent == null ? '' : ' extends ${ctx.type(parent)}';
    // The constructor: every member is required on the wire (OT-WIRE-552). A clientDefault
    // makes the Dart parameter optional; the writer still writes the member.
    out
      ..writeln(
        '$modifier class ${_declaredName(d)}$extendsClause with ${d.name}Mappable${_typeParameters(d)} {',
      )
      ..write(
        _doc(
          '  ',
          hasClientDefault
              ? 'Creates a `${d.name}`; a member with a client default may be omitted.'
              : 'Creates a `${d.name}`; every member is required.',
        ),
      );
    // Every required parameter before every defaulted one (`always_put_required_named_parameters_first`),
    // each group in wire order: inherited members, then own members by position (issue 28).
    final ordered = [
      for (final m in inherited)
        _ctorParam(m.decl, inherited: true, memberType: memberType),
      for (final m in own)
        _ctorParam(m, inherited: false, memberType: memberType),
    ];
    final params = [
      ...ordered.where((p) => p.startsWith('required ')),
      ...ordered.where((p) => !p.startsWith('required ')),
    ];
    final initializers = [
      for (final m in own)
        if (needsFreeze(m.type)) '${m.name} = ${ctx.freeze(m.type, m.name)}',
    ];
    final constructor = StringBuffer('  ${isConst ? 'const ' : ''}${d.name}(');
    if (params.isNotEmpty) {
      constructor.write('{${params.join(', ')}}');
    }
    constructor.write(')');
    if (initializers.isNotEmpty) {
      constructor.write(' : ${initializers.join(', ')}');
    }
    constructor.writeln(';');
    out
      ..write(constructor)
      ..writeln();
    for (final m in own) {
      out
        ..write(
          _doc(
            '  ',
            [
              if (m.description != null) m.description!,
              'Wire member `${m.name}`, position ${m.position}.',
            ].join('\n'),
            obsolete: m.obsolete,
            user: true,
          ),
        )
        ..writeln('  @MappableField(hook: SerializationRefused())')
        ..writeln('  final ${memberType(m)} ${m.name};')
        ..writeln();
    }
    out.writeln('}\n');
    return out.toString();
  }

  // ---- codecs ----

  /// The statements a codec function body needs: a helper to declare `reason` as `var` only when it is assigned again.
  String _declareReason(String first, String rest) => rest.contains('reason = ')
      ? 'var reason = $first;'
      : 'final reason = $first;';

  String _codec(_Plan p, _Context ctx) {
    final d = p.decl;
    final valueType = p.dartType(ctx);
    final isCase = d is ObjectDecl && _caseTypes.contains(d.name);
    final out = StringBuffer(
      _doc(
        '',
        'The strict JSON and MessagePack codecs of [${d.name}]'
            '${p.args.isEmpty ? '' : ' closed by ${p.args.map((a) => '`$a`').join(', ')}'}.',
      ),
    )..writeln('abstract final class ${p.codecName} {');
    if (d is UnionDecl) {
      _unionCodec(d, valueType, out, ctx);
    } else {
      out
        ..writeln(
          '  static const List<String> _names = [${[for (final m in p.members) dartString(m.decl.name)].join(', ')}];',
        )
        ..writeln();
      for (final wire in _Wire.values) {
        out
          ..write(_writeFunction(p, wire, ctx, valueType, isCase))
          ..write(_readFunction(p, wire, ctx, valueType, isCase));
      }
    }
    out.writeln('}\n');
    return out.toString();
  }

  /// The reader and writer of a member's value as a statement block.
  String _writeValue(
    TypeRef t,
    String expr,
    _Wire wire,
    _Context ctx,
    String local,
  ) {
    switch (t) {
      case NullableRef(:final item):
        return 'final $local = $expr;\n'
            'if ($local == null) {\n  w.writeNull();\n} else {\n${_writeValue(item, local, wire, ctx, '${local}n')}}\n';
      case KindRef(:final kind):
        final call = writeCall(kind, 'w', expr);
        return writerRefuses(kind) ? _check(call) : '$call;\n';
      case ListRef() || MapRef():
        return _check('_write${wire.suffix}${ctx.indexOf(t)}(w, $expr)');
      case DeclRef(:final name, :final args):
        ctx.codecs.add(name);
        return _check(
          '${_codecName(DeclRef(name, args))}.write${wire.suffix}(w, $expr)',
        );
      case ParamRef():
        throw StateError('a type parameter is never written: $t');
    }
  }

  String _check(String call) =>
      'reason = $call;\nif (reason != WireReason.none) {\n  return reason;\n}\n';

  /// Reads a value of [t] into a new local [target]; returns from the function with null on a refusal.
  String _readValue(
    TypeRef t,
    String target,
    _Wire wire,
    _Context ctx, {
    String reader = 'r',
  }) {
    if (t case NullableRef(:final item)) {
      return '${ctx.type(item)}? $target;\n'
          'if (!$reader.consumeNull()) {\n'
          '  $target = ${_readExpression(item, wire, ctx, reader)};\n'
          '  if ($target == null) {\n    return null;\n  }\n}\n';
    }
    return 'final $target = ${_readExpression(t, wire, ctx, reader)};\n'
        'if ($target == null) {\n  return null;\n}\n';
  }

  String _readExpression(TypeRef t, _Wire wire, _Context ctx, String reader) {
    switch (t) {
      case KindRef(:final kind):
        return readCall(kind, reader);
      case ListRef() || MapRef():
        return '_read${wire.suffix}${ctx.indexOf(t)}($reader)';
      case DeclRef(:final name, :final args):
        ctx.codecs.add(name);
        return '${_codecName(DeclRef(name, args))}.read${wire.suffix}($reader)';
      case NullableRef() || ParamRef():
        throw StateError('not a plain read: $t');
    }
  }

  String _writeFunction(
    _Plan p,
    _Wire wire,
    _Context ctx,
    String valueType,
    bool isCase,
  ) {
    final members = StringBuffer();
    for (var i = 0; i < p.members.length; i++) {
      final m = p.members[i];
      if (wire == _Wire.json) {
        members.write(_check('w.writeMemberName(${dartString(m.decl.name)})'));
      }
      members.write(
        _writeValue(m.type, 'value.${m.decl.name}', wire, ctx, 'n$i'),
      );
    }
    final close = wire == _Wire.json
        ? 'w.writeObjectEnd();'
        : 'w.endContainer();';
    final start = wire == _Wire.json
        ? 'w.writeObjectStart()'
        : 'w.writeArrayHeader(${p.members.length})';
    final out = StringBuffer();
    final doc = _doc(
      '  ',
      'Writes [value] as ${wire == _Wire.json ? 'a JSON object' : 'a MessagePack array'} of its ${p.members.length} members in position order. Returns the reason of the first refusal.',
    );
    if (isCase) {
      // The union calls the members function after its own head; the type's own writer adds the head.
      out
        ..write(
          _doc(
            '  ',
            'Writes the members of [value] and closes it, for a union that has written the head.',
          ),
        )
        ..writeln(
          '  static WireReason _write${wire.suffix}Members(${wire.writerType} w, $valueType value) {',
        );
      final body = _cascade('$members$close\nreturn WireReason.none;\n');
      out
        ..writeln(
          body.contains('reason = ') ? '    var reason = WireReason.none;' : '',
        )
        ..writeln(_indent(body))
        ..writeln('  }')
        ..writeln()
        ..write(doc)
        ..writeln(
          '  static WireReason write${wire.suffix}(${wire.writerType} w, $valueType value) {',
        )
        ..writeln('    final reason = $start;')
        ..writeln(
          '    return reason != WireReason.none ? reason : _write${wire.suffix}Members(w, value);',
        )
        ..writeln('  }')
        ..writeln();
      return out.toString();
    }
    final body = _cascade('$members$close\nreturn WireReason.none;\n');
    out
      ..write(doc)
      ..writeln(
        '  static WireReason write${wire.suffix}(${wire.writerType} w, $valueType value) {',
      )
      ..writeln('    ${_declareReason(start, body)}')
      ..writeln(
        '    if (reason != WireReason.none) {\n      return reason;\n    }',
      )
      ..writeln(_indent(body))
      ..writeln('  }')
      ..writeln();
    return out.toString();
  }

  /// Joins runs of consecutive `w.call();` statements into one cascade (`cascade_invocations`).
  String _cascade(String body) {
    final out = <String>[];
    final call = RegExp(r'^w\.(.+);$');
    final cascaded = RegExp(r'^w\.\.(.+);$');
    for (final line in body.split('\n')) {
      final match = call.firstMatch(line);
      if (match == null || out.isEmpty) {
        out.add(line);
        continue;
      }
      final previous = out.last;
      if (cascaded.hasMatch(previous)) {
        out[out.length - 1] =
            '${previous.substring(0, previous.length - 1)}..${match.group(1)};';
      } else if (call.hasMatch(previous)) {
        out[out.length - 1] =
            'w..${call.firstMatch(previous)!.group(1)}..${match.group(1)};';
      } else {
        out.add(line);
      }
    }
    return out.join('\n');
  }

  String _indent(String text) =>
      text.split('\n').map((l) => l.isEmpty ? l : '    $l').join('\n');

  String _readFunction(
    _Plan p,
    _Wire wire,
    _Context ctx,
    String valueType,
    bool isCase,
  ) {
    final members = StringBuffer();
    final args = <String>[];
    for (var i = 0; i < p.members.length; i++) {
      final m = p.members[i];
      if (wire == _Wire.json) {
        members.write(
          'if (!r.readMemberName(_names, $i)) {\n  return null;\n}\n',
        );
      }
      members.write(_readValue(m.type, 'm$i', wire, ctx));
      args.add('${m.decl.name}: m$i');
    }
    final close = wire == _Wire.json
        ? 'if (!r.endObject(_names)) {\n  return null;\n}\n'
        : 'r.endContainer();\n';
    final constant = args.isEmpty && _constCapable(p.decl) ? 'const ' : '';
    final construct = 'return $constant$valueType(${args.join(', ')});\n';
    final head = wire == _Wire.json
        ? 'if (!r.beginObject()) {\n  return null;\n}\n'
        : 'if (!r.beginObject(${p.members.length})) {\n  return null;\n}\n';
    final out = StringBuffer();
    final doc = _doc(
      '  ',
      'Reads a `${p.decl.name}` from ${wire == _Wire.json ? 'JSON' : 'MessagePack'}; null after a refusal, with the reason on the reader.',
    );
    if (isCase) {
      out
        ..write(
          _doc(
            '  ',
            'Reads the members of a `${p.decl.name}` after the head a union has read.',
          ),
        )
        ..writeln(
          '  static $valueType? _read${wire.suffix}Members(${wire.readerType} r) {',
        )
        ..writeln(_indent('$members$close$construct'))
        ..writeln('  }')
        ..writeln()
        ..write(doc)
        ..writeln(
          '  static $valueType? read${wire.suffix}(${wire.readerType} r) {',
        )
        ..writeln(_indent(head))
        ..writeln('    return _read${wire.suffix}Members(r);')
        ..writeln('  }')
        ..writeln();
      return out.toString();
    }
    out
      ..write(doc)
      ..writeln(
        '  static $valueType? read${wire.suffix}(${wire.readerType} r) {',
      )
      ..writeln(_indent('$head$members$close$construct'))
      ..writeln('  }')
      ..writeln();
    return out.toString();
  }

  // ---- unions ----

  void _unionCodec(
    UnionDecl d,
    String valueType,
    StringBuffer out,
    _Context ctx,
  ) {
    final cases = d.cases;
    String count(UnionCase c) => '${catalog.wireMembers(c.type).length}';
    out
      ..writeln(
        '  static const List<String> _caseIds = [${[for (final c in cases) dartString(c.id)].join(', ')}];',
      )
      ..writeln(
        '  static const List<int> _memberCounts = [${[for (final c in cases) count(c)].join(', ')}];',
      )
      ..writeln();
    for (final wire in _Wire.values) {
      final readers = '_${wire == _Wire.json ? 'json' : 'messagePack'}Readers';
      final heads = [
        for (var i = 0; i < cases.length; i++)
          wire == _Wire.json
              ? '${cases[i].type}() => w.writeUnionStart(${dartString(cases[i].id)}),'
              : '${cases[i].type}() => w.writeUnionStart($i, ${count(cases[i])}),',
      ];
      final bodies = [
        for (final c in cases)
          'final ${c.type} v => ${c.type}Codec._write${wire.suffix}Members(w, v),',
      ];
      for (final c in cases) {
        ctx.referenced.add(c.type);
      }
      out
        ..write(
          _doc(
            '  ',
            'Writes [value] as ${wire == _Wire.json ? 'a JSON object that starts with its case id' : 'a MessagePack array that starts with its case tag'}. Returns the reason of the first refusal.',
          ),
        )
        ..writeln(
          '  static WireReason write${wire.suffix}(${wire.writerType} w, $valueType value) {',
        )
        ..writeln('    final reason = switch (value) {')
        ..writeln(heads.join('\n'))
        ..writeln('    };')
        ..writeln('    if (reason != WireReason.none) {')
        ..writeln('      return reason;')
        ..writeln('    }')
        ..writeln('    return switch (value) {')
        ..writeln(bodies.join('\n'))
        ..writeln('    };')
        ..writeln('  }')
        ..writeln()
        ..writeln(
          '  static const List<$valueType? Function(${wire.readerType})> $readers = [${[for (final c in cases) '${c.type}Codec._read${wire.suffix}Members'].join(', ')}];',
        )
        ..writeln()
        ..write(
          _doc(
            '  ',
            'Reads a `${d.name}` from ${wire == _Wire.json ? 'JSON' : 'MessagePack'}; null after a refusal, with the reason on the reader.',
          ),
        )
        ..writeln(
          '  static $valueType? read${wire.suffix}(${wire.readerType} r) {',
        )
        ..writeln(
          '    final index = r.readUnionStart(${wire == _Wire.json ? '_caseIds' : '_memberCounts'});',
        )
        ..writeln('    return index == null ? null : $readers[index](r);')
        ..writeln('  }')
        ..writeln();
    }
  }

  // ---- collection helpers ----

  /// The function that copies a collection of collections unmodifiable, one level of nesting per call.
  String _freezeHelper(TypeRef c, _Context ctx) {
    final i = (ctx.freezers.keys.toList()..sort()).indexOf(c.toString());
    final dart = ctx.helperType(c);
    final (element, uuidKey) = _elementOf(c);
    final key = uuidKey ? 'UuidValue' : 'String';
    final body = c is ListRef
        ? 'List<${ctx.helperType(element)}>.unmodifiable([for (final e in v) ${ctx.freeze(element, 'e')}])'
        : 'Map<$key, ${ctx.helperType(element)}>.unmodifiable({for (final e in v.entries) e.key: ${ctx.freeze(element, 'e.value')}})';
    return '${_doc('', 'Copies a `$c` into an unmodifiable one, all the way down.')}'
        '$dart _freeze$i($dart v) => $body;\n\n';
  }

  String _helpers(TypeRef c, _Context ctx) {
    final i = ctx.indexOf(c);
    final out = StringBuffer();
    final dartType = ctx.helperType(c);
    for (final wire in _Wire.values) {
      out
        ..write(_doc('', 'Writes a `$c`.'))
        ..writeln(
          'WireReason _write${wire.suffix}$i(${wire.writerType} w, $dartType v) {',
        );
      final body = _helperWriteBody(c, wire, ctx);
      out
        ..writeln(body)
        ..writeln('}\n')
        ..write(_doc('', 'Reads a `$c`.'))
        ..writeln('$dartType? _read${wire.suffix}$i(${wire.readerType} r) {')
        ..writeln(_helperReadBody(c, wire, ctx))
        ..writeln('}\n');
    }
    return out.toString();
  }

  /// The element (or map value) type of a collection and whether its keys are uuids.
  (TypeRef, bool) _elementOf(TypeRef c) => switch (c) {
    ListRef(:final item) => (item, false),
    MapRef(:final value, :final uuidKey) => (value, uuidKey),
    _ => throw StateError('not a collection: $c'),
  };

  String _helperWriteBody(TypeRef c, _Wire wire, _Context ctx) {
    final isList = c is ListRef;
    final (element, uuidKey) = _elementOf(c);
    final String start;
    final String end;
    if (wire == _Wire.json) {
      start = isList ? 'w.writeArrayStart()' : 'w.writeObjectStart()';
      end = isList ? 'w.writeArrayEnd();' : 'w.writeObjectEnd();';
    } else {
      start = isList
          ? 'w.writeArrayHeader(v.length)'
          : 'w.writeMapHeader(v.length)';
      end = 'w.endContainer();';
    }
    final loop = StringBuffer();
    if (isList && element is KindRef && !writerRefuses(element.kind)) {
      loop.writeln('v.forEach(w.write${kindMethodSuffix(element.kind)});');
    } else if (isList) {
      loop
        ..writeln('for (final item in v) {')
        ..write(_indent(_writeValue(element, 'item', wire, ctx, 'n')))
        ..writeln('}');
    } else {
      final compare = uuidKey
          ? 'MapKeyOrder.compareUuid'
          : 'MapKeyOrder.compare';
      loop
        ..writeln('final entries = v.entries.toList()')
        ..writeln('  ..sort((a, b) => $compare(a.key, b.key));')
        ..writeln('for (final entry in entries) {')
        ..write(
          _indent(
            _check('w.writeMap${uuidKey ? 'Uuid' : ''}Key(entry.key)') +
                _writeValue(element, 'entry.value', wire, ctx, 'n'),
          ),
        )
        ..writeln('}');
    }
    final rest = _cascade('$loop$end\nreturn WireReason.none;\n');
    return _indent(
      '${_declareReason(start, rest)}\nif (reason != WireReason.none) {\n  return reason;\n}\n$rest',
    );
  }

  String _helperReadBody(TypeRef c, _Wire wire, _Context ctx) {
    final isList = c is ListRef;
    final (element, uuidKey) = _elementOf(c);
    final itemType = ctx.helperType(element);
    final keyType = uuidKey ? 'UuidValue' : 'String';
    final collection = isList ? '<$itemType>[]' : '<$keyType, $itemType>{}';
    final add = isList ? 'items.add(item);' : 'items[key] = item;';
    final readKey = isList
        ? ''
        : 'final key = r.readMap${uuidKey ? 'Uuid' : ''}Key();\nif (key == null) {\n  return null;\n}\n';
    final readItem = _readValue(element, 'item', wire, ctx);
    final body = StringBuffer();
    if (wire == _Wire.json) {
      final startCall = isList ? 'r.readArrayStart()' : 'r.readObjectStart()';
      final nextCall = isList ? 'r.readArrayNext()' : 'r.readObjectNext()';
      body
        ..writeln('var more = $startCall;')
        ..writeln('if (more == null) {\n  return null;\n}')
        ..writeln('final items = $collection;')
        ..writeln('while (more!) {')
        ..write(
          _indent(
            '$readKey$readItem$add\nmore = $nextCall;\nif (more == null) {\n  return null;\n}\n',
          ),
        )
        ..writeln('}')
        ..writeln('return items;');
    } else {
      final header = isList ? 'r.readArrayHeader()' : 'r.readMapHeader()';
      body
        ..writeln('final count = $header;')
        ..writeln('if (count == null) {\n  return null;\n}')
        ..writeln('final items = $collection;')
        ..writeln('for (var i = 0; i < count; i++) {')
        ..write(_indent('$readKey$readItem$add\n'))
        ..writeln('}')
        ..writeln('r.endContainer();')
        ..writeln('return items;');
    }
    return _indent(body.toString());
  }
}
