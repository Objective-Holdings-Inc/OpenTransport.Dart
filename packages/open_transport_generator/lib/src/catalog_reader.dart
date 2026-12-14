// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';
import 'dart:math' show min;

import 'catalog_model.dart';
import 'dart_names.dart';
import 'finding.dart';
import 'lossless_json.dart';
import 'service_rules.dart';
import 'text_safety.dart';

/// The one catalog format minor this reader implements (`catalog.md` OT-CAT-002): format `1.0`.
const int _supportedMajor = 1;
const int _supportedMinor = 0;

/// The 27 leaf kinds (`catalog.md` section 5).
const Set<String> catalogKinds = {
  'int8',
  'int16',
  'int32',
  'int64',
  'int128',
  'uint8',
  'uint16',
  'uint32',
  'uint64',
  'uint128',
  'binary16',
  'binary32',
  'binary64',
  'binary128',
  'decimal32',
  'decimal64',
  'decimal128',
  'boolean',
  'string',
  'bytes',
  'uuid',
  'uri',
  'datetime',
  'date',
  'time',
  'duration',
  'json',
};

/// The ten integer kinds a `clientDefault` may name (OT-CAT-110).
const Set<String> _integerKinds = {
  'int8',
  'int16',
  'int32',
  'int64',
  'int128',
  'uint8',
  'uint16',
  'uint32',
  'uint64',
  'uint128',
};

/// Names that spell a CLR-only or legacy kind (OT-CAT-050): refused as `banned-kind`.
const Set<String> _bannedKinds = {
  'money',
  'decimal',
  'f16',
  'f32',
  'f64',
  'f128',
  'set',
  'integer',
  'number',
  'int',
  'long',
  'short',
  'byte',
  'bool',
  'float',
  'double',
  'char',
  'object',
  'dynamic',
  'Guid',
  'DateTime',
  'DateTimeOffset',
  'TimeSpan',
  'Decimal',
};

/// The type names that generated code uses unqualified (OT-CAT-091).
/// The type names that generated code uses unqualified (OT-CAT-091), as `catalog.md` lists them.
const Set<String> reservedTypeNames = {
  'ArgumentError',
  'Array',
  'BigInt',
  'Binary128',
  'Bool',
  'Boolean',
  'Byte',
  'Char',
  'Comparable',
  'DataContract',
  'DataMember',
  'DateOnly',
  'DateTime',
  'DateTimeOffset',
  'Decimal',
  'Decimal128',
  'Decimal32',
  'Decimal64',
  'Dictionary',
  'Double',
  'Duration',
  'Dynamic',
  'Enum',
  'EnumMember',
  'Error',
  'Exception',
  'Flags',
  'Float128',
  'Float16',
  'Float32',
  'FormatException',
  'Future',
  'Guid',
  'Half',
  'IReadOnlyCollection',
  'IReadOnlyDictionary',
  'IReadOnlyList',
  'IReadOnlySet',
  'Int',
  'Int128',
  'Int16',
  'Int32',
  'Int64',
  'IntPtr',
  'Integer',
  'Iterable',
  'Iterator',
  'JsonNode',
  'JsonValue',
  'KnownType',
  'List',
  'LocalDate',
  'LocalTime',
  'Map',
  'MappableClass',
  'MappableEnum',
  'MappableField',
  'MappableValue',
  'Never',
  'Null',
  'Nullable',
  'Numerics',
  'Object',
  'OffsetDateTime',
  'OpenTransport',
  'OtReader',
  'OtWriter',
  'Pattern',
  'RangeError',
  'Record',
  'SByte',
  'Serialization',
  'Set',
  'Single',
  'StackTrace',
  'StateError',
  'Stream',
  'String',
  'Symbol',
  'System',
  'Task',
  'TimeOnly',
  'TimeSpan',
  'Type',
  'TypeError',
  'UInt128',
  'UInt16',
  'UInt32',
  'UInt64',
  'UIntPtr',
  'Uint128',
  'Uint64',
  'Uint8List',
  'UnsupportedError',
  'Uri',
  'Uuid',
  'UuidValue',
  'Void',
};

/// The member names every object has (OT-CAT-092), with a lowercase first letter.
const Set<String> _reservedMemberNames = {
  'equals',
  'getHashCode',
  'toString',
  'getType',
  'referenceEquals',
  'memberwiseClone',
  'finalize',
  'equalityContract',
  'deconstruct',
  'printMembers',
  'hashCode',
  'runtimeType',
  'noSuchMethod',
  'copyWith',
  'identical',
  'print',
};

/// The names a Dart `enum` defines itself (OT-CAT-092), with a lowercase first letter.
const Set<String> _reservedEnumMemberNames = {
  'values',
  'index',
  'name',
  'hashCode',
  'toString',
  'runtimeType',
  'noSuchMethod',
};

/// The names a generated flags type defines itself (beyond [_reservedEnumMemberNames]), with a lowercase first letter. `none`
/// and `all` are not here: a catalog may declare them, and the declared member replaces the generated one.
const Set<String> _reservedFlagsMemberNames = {
  'bits',
  'isEmpty',
  'isNotEmpty',
  'contains',
  'containsAny',
  'without',
  'describe',
  'fromBits',
};

int _byValueThenName(EnumValue a, EnumValue b) {
  final byValue = a.value.compareTo(b.value);
  return byValue != 0 ? byValue : a.name.compareTo(b.name);
}

const Set<String> _enumUnderlying = {
  'int8',
  'int16',
  'int32',
  'int64',
  'uint8',
  'uint16',
  'uint32',
  'uint64',
};

final RegExp _typeName = RegExp(r'^[A-Z][A-Za-z0-9]*$');
final RegExp _wireName = RegExp(r'^[a-z][A-Za-z0-9]*$');
final RegExp _enumMemberName = RegExp(r'^[A-Za-z][A-Za-z0-9]*$');
final RegExp _expressionChars = RegExp(r'^[A-Za-z0-9<>,]+$');
final RegExp _majorMinor = RegExp(r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$');
final RegExp _serviceId = RegExp(r'^[a-z][a-z0-9]*(-[a-z0-9]+)*$');
final RegExp _roleName = RegExp(r'^[A-Za-z][A-Za-z0-9._-]*$');

const Set<String> _operationShapes = {
  'unary',
  'server-stream',
  'client-stream',
  'duplex',
  'push',
};
const Set<String> _httpMethods = {'GET', 'DELETE', 'POST', 'PATCH'};
const Set<String> _transportNames = {'rest', 'websocket', 'webtransport'};
const Set<int> _problemStatuses = {400, 401, 403, 404, 409, 413, 422, 429, 503};

/// How deep [t] nests collections and generic uses.
int _nesting(TypeRef t) => switch (t) {
  ListRef(:final item) => 1 + _nesting(item),
  MapRef(:final value) => 1 + _nesting(value),
  NullableRef(:final item) => _nesting(item),
  DeclRef(:final args) =>
    args.isEmpty ? 0 : 1 + args.map(_nesting).reduce((a, b) => a > b ? a : b),
  KindRef() || ParamRef() => 0,
};

/// The limits of OT-CAT-022: closed uses of templates and parts of one expression.
const int _maxClosedUses = 512;

/// The most collections and generic uses one type expression nests: the depth limit of the wire (OT-WIRE-600).
const int _maxNesting = 64;

/// The most characters of a type expression (OT-CAT-052).
const int _maxExpressionLength = 4096;
const int _maxExpressionParts = 1024;

/// The member visits of all closings of one catalog. The number is the reference checker's work cap (`MAX_WORK`); the
/// unit is not the reference's, which counts the closed uses the finite-value pass reaches.
const int _maxCloseWork = 100000;

/// The separators that a member type may have once its parameters are closed. A closed use of at most 1,024 parts has at
/// most 1,023 separators (one fewer than its parts) and the wrappers around it, a list or a map (at most 64 deep) and a
/// nullable (at most one per list or map), add at most 3 each, 384 in all. A member that has more holds a use of more
/// than 1,024 parts, which the closing refuses (OT-CAT-022), so refusing it here changes no verdict.
const int _maxVisitSeparators = _maxExpressionParts + 6 * _maxNesting;

/// The characters that a member type may have once its parameters are closed, and the characters of all the member types
/// that the closings of one catalog build. Names have no length limit of their own, so the parts limit does not bound the
/// text: 1,024 parts of names of 3,000 characters are 3 MB, and every nested use is printed again.
const int _maxVisitChars = 16 * 1024;
const int _maxCloseChars = 8 * 1024 * 1024;

/// Reads and checks a catalog from UTF-8 [bytes]. Throws a [CatalogRefusal] with every finding when the text is
/// refused; invalid UTF-8 is a `schema` finding of the document.
Catalog readCatalogBytes(List<int> bytes) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException catch (e) {
    throw CatalogRefusal([Finding('schema', '', 'not UTF-8: ${e.message}')]);
  }
  return readCatalog(text);
}

/// Reads and checks the catalog [text] against the rules the generator consumes (see `generator.md`): the shape of
/// the document and of every type, and every rule whose violation would make the generated code wrong. Throws a
/// [CatalogRefusal] with every finding, sorted by path and code.
Catalog readCatalog(String text) => _Reader().read(text);

final class _RawMember {
  _RawMember(
    this.path,
    this.name,
    this.typeText,
    this.position,
    this.order,
    this.description,
    this.obsolete, {
    this.hasClientDefault = false,
    this.clientDefault,
  });

  final String path;
  final String name;
  final String typeText;
  final int position;
  final BigInt? order;
  final String? description;
  final String? obsolete;
  final bool hasClientDefault;
  final Object? clientDefault;
}

final class _RawCase {
  _RawCase(this.path, this.id, this.type, this.tag);

  final String path;
  final String id;
  final String type;
  final int tag;
}

final class _RawType {
  _RawType(this.index, this.entry, this.name, this.path);

  final int index;
  final String entry;
  final String name;
  final String path;
  String? description;
  String? obsolete;
  String? parentText;
  List<String> parameters = const [];
  bool isAbstract = false;
  bool shapeFault = false;
  List<_RawMember> members = const [];
  String underlying = '';
  bool isFlags = false;
  List<
    ({
      String path,
      String name,
      BigInt value,
      String? description,
      String? obsolete,
    })
  >
  values = const [];
  List<_RawCase> cases = const [];
  bool get isObject => entry == 'object';
  bool get isEnum => entry == 'enum';
  bool get isUnion => entry == 'union';
}

/// What the parent chain of one type says, found once for the catalog: the level above it, the top of the chain, how many
/// members the levels above rank, and the members whose wire name a level above, or an earlier member, has.
final class _ChainFacts {
  _ChainFacts(this.above, this.root, this.offset, this.childOffset);

  final _RawType? above;
  final _RawType root;
  final int offset;

  /// The offset of a level below this one: this one's own ranked members added.
  final int childOffset;
  final List<_RawMember> duplicates = [];
}

final class _RawExpr {
  _RawExpr(this.name, this.args);

  final String name;
  final List<_RawExpr> args;
}

/// The most UTF-16 code units of a description or an obsolete message, of a title (OT-CAT-011).
const int _maxTextUnits = 4096;
const int _maxTitleUnits = 256;

/// The most entries of `closedUses` (OT-CAT-004).
const int _maxClosedUseEntries = 1024;

final class _Reader {
  /// The entries of `closedUses` by index; null where the entry is no string of the grammar's characters.
  List<String?> _closedUses = const [];
  final Map<(String, String), Finding> _findings = {};

  /// The types whose members have a fault that makes their ranks meaningless.
  final Set<String> _memberFaults = {};

  /// The chain of every type whose chain is whole (no cycle, no unresolved parent), and those types parent first.
  final Map<_RawType, _ChainFacts> _chains = {};
  final List<_RawType> _chainOrder = [];
  Set<_RawType>? _faultyChains;

  /// The case types of a union, and the first union to list a case type: asked once per union and per case.
  final Map<_RawType, Set<String>> _caseTypeSets = {};

  /// The declared values of an enum, asked once per enum for the members that have a `clientDefault` of it.
  final Map<_RawType, Set<BigInt>> _enumValueSets = {};
  Map<String, _RawType>? _firstUnionOfCase;

  /// Whether closing the templates hit a limit of OT-CAT-022: the finite-value check does not run on that catalog.
  bool _limitReported = false;

  /// The member visits of every closing of the catalog so far, and the characters of the member types they built; the
  /// budgets are [_maxCloseWork] and [_maxCloseChars] for all of them.
  int _closeWork = 0;
  int _closeChars = 0;

  /// Takes one member visit of [chars] characters from the budgets of the catalog. The 512 closed uses of OT-CAT-022 bound
  /// one closing, and the body of every template is closed on its own, so without these budgets the work would grow with
  /// the number of templates times the uses in their bodies. When a budget is gone the catalog is refused with
  /// `generic-instantiation-limit` at [origin], once, and no closing goes on.
  bool _spend(String origin, int chars) {
    if (_closeWork > _maxCloseWork || _closeChars > _maxCloseChars) {
      return false;
    }
    _closeWork++;
    _closeChars += chars;
    if (_closeWork > _maxCloseWork || _closeChars > _maxCloseChars) {
      _limitReported = true;
      _add(
        'generic-instantiation-limit',
        origin,
        'closing the templates of the catalog needs more than $_maxCloseWork member visits or $_maxCloseChars characters: the check stops here (OT-CAT-022)',
      );
      return false;
    }
    return true;
  }

  void _add(String code, String path, String message) =>
      _findings.putIfAbsent((code, path), () => Finding(code, path, message));

  Catalog read(String text) {
    final Object? document;
    try {
      document = parseLosslessJson(text);
    } on FormatException catch (e) {
      throw CatalogRefusal([Finding('schema', '', 'not JSON: ${e.message}')]);
    }
    // A lone surrogate is refused before any other rule is read (OT-CAT-011).
    _checkSurrogates(document, '');
    if (_findings.isNotEmpty) {
      throw CatalogRefusal(_findings.values);
    }
    final root = _object(
      document,
      '',
      {r'$schema', 'format', 'info', 'types', 'services', 'closedUses'},
      {'format', 'info', 'types', 'services'},
    );
    if (root == null) {
      throw CatalogRefusal(_findings.values);
    }
    _checkSchemaText(root);
    _readClosedUses(root);
    final format = _string(root, 'format', '');
    var title = '';
    var apiVersion = '';
    if (format != null) {
      if (!_majorMinor.hasMatch(format)) {
        _add('schema', '/format', 'the format is "<major>.<minor>"');
      } else {
        final parts = format.split('.');
        if (BigInt.parse(parts[0]) != BigInt.from(_supportedMajor) ||
            BigInt.parse(parts[1]) > BigInt.from(_supportedMinor)) {
          _add(
            'unsupported-format',
            '/format',
            'this reader implements format $_supportedMajor.$_supportedMinor',
          );
          throw CatalogRefusal(_findings.values);
        }
      }
    }
    final info = _object(
      root['info'],
      '/info',
      {'title', 'version'},
      {'title', 'version'},
    );
    if (info != null) {
      title = _string(info, 'title', '/info', nonEmpty: true) ?? '';
      apiVersion = _string(info, 'version', '/info') ?? '';
      if (apiVersion.isNotEmpty && !_majorMinor.hasMatch(apiVersion)) {
        _add('schema', '/info/version', 'the API version is "<major>.<minor>"');
      }
    }
    final services = root['services'];
    if (root.containsKey('services') && services is! List<Object?>) {
      _add('schema', '/services', 'services is an array');
    }
    final types = <_RawType>[];
    final typeList = root['types'];
    if (typeList is! List<Object?>) {
      if (typeList != null || root.containsKey('types')) {
        _add('schema', '/types', 'types is an array');
      }
    } else {
      for (var i = 0; i < typeList.length; i++) {
        final raw = _readType(typeList[i], i);
        if (raw != null) {
          types.add(raw);
        }
      }
    }
    if (_findings.values.any((f) => f.code == 'schema')) {
      // A fault of the shape ends the reading, as it does for CatalogCheck: the rules read a document of the right shape.
      // `invalid-text` is OT-CAT-011, not a shape fault: services still have to be walked so every free-text field is checked.
      throw CatalogRefusal(_findings.values);
    }
    final catalog = _check(
      types,
      title,
      apiVersion,
      format ?? '',
      services is List<Object?> ? services : null,
    );
    if (_findings.isNotEmpty) {
      throw CatalogRefusal(_findings.values);
    }
    return catalog!;
  }

  // ---- shape ----

  /// A lone surrogate in a string of the catalog: in a value it is `invalid-text` at its pointer, in a key the
  /// document is no JSON for this format (OT-CAT-011).
  void _checkSurrogates(Object? value, String path) {
    switch (value) {
      case final String text when hasLoneSurrogate(text):
        _add(
          'invalid-text',
          path,
          'a string with a lone surrogate (OT-CAT-011)',
        );
      case final Map<String, Object?> map:
        for (final entry in map.entries) {
          if (hasLoneSurrogate(entry.key)) {
            _add(
              'schema',
              '',
              'a member name with a lone surrogate is no text of this format (OT-CAT-011)',
            );
          } else {
            _checkSurrogates(entry.value, pointer(path, entry.key));
          }
        }
      case final List<Object?> list:
        for (var i = 0; i < list.length; i++) {
          _checkSurrogates(list[i], pointer(path, i));
        }
      default:
        break;
    }
  }

  /// `closedUses` is a non-empty array of at most 1,024 type expressions (OT-CAT-004).
  void _readClosedUses(Map<String, Object?> root) {
    if (!root.containsKey('closedUses')) {
      return;
    }
    final value = root['closedUses'];
    if (value is! List<Object?> ||
        value.isEmpty ||
        value.length > _maxClosedUseEntries) {
      _add(
        'schema',
        '/closedUses',
        'closedUses is an array of 1 to $_maxClosedUseEntries type expressions, and is absent when there are none',
      );
      return;
    }
    _closedUses = [
      for (var i = 0; i < value.length; i++)
        _typeExpressionText(value[i], pointer('/closedUses', i)),
    ];
  }

  String? _typeExpressionText(Object? value, String path) {
    if (value is! String ||
        value.isEmpty ||
        value.length > _maxExpressionLength ||
        !_expressionChars.hasMatch(value)) {
      _add(
        'schema',
        path,
        'a type expression of 1 to $_maxExpressionLength characters of A-Z a-z 0-9 < > , was expected',
      );
      return null;
    }
    return value;
  }

  /// `$schema` is free text of one line (OT-CAT-011).
  void _checkSchemaText(Map<String, Object?> root) {
    final value = root[r'$schema'];
    if (value is String) {
      final bad = invalidText(
        value,
        maxUnits: _maxTitleUnits,
        singleLine: true,
      );
      if (bad != null) {
        _add(
          'invalid-text',
          r'/$schema',
          'the text of \$schema is refused: $bad (OT-CAT-011)',
        );
      }
    } else if (root.containsKey(r'$schema')) {
      _add('schema', r'/$schema', 'a string was expected');
    }
  }

  Map<String, Object?>? _object(
    Object? value,
    String path,
    Set<String> keys,
    Set<String> required,
  ) {
    if (value is! Map<String, Object?>) {
      _add('schema', path, 'an object was expected');
      return null;
    }
    for (final key in value.keys) {
      if (!keys.contains(key)) {
        _add(
          'schema',
          pointer(path, key),
          'the key "$key" is not in the catalog format',
        );
      }
    }
    for (final key in required) {
      if (!value.containsKey(key)) {
        _add('schema', path, 'the key "$key" is required');
      }
    }
    return value;
  }

  String? _string(
    Map<String, Object?> map,
    String key,
    String path, {
    bool nonEmpty = false,
  }) {
    if (!map.containsKey(key)) {
      return null;
    }
    final value = map[key];
    if (value is! String || (nonEmpty && value.isEmpty)) {
      _add(
        'schema',
        pointer(path, key),
        'a ${nonEmpty ? 'non-empty ' : ''}string was expected',
      );
      return null;
    }
    if (key == 'title' ||
        key == 'description' ||
        key == 'obsolete' ||
        key == 'summary') {
      final bad = invalidText(
        value,
        maxUnits: key == 'description' || key == 'obsolete'
            ? _maxTextUnits
            : _maxTitleUnits,
        singleLine: key == 'title' || key == 'summary',
      );
      if (bad != null) {
        _add(
          'invalid-text',
          pointer(path, key),
          'the text of $key is refused: $bad (OT-CAT-011)',
        );
        return null;
      }
    }
    return value;
  }

  BigInt? _integer(Map<String, Object?> map, String key, String path) {
    if (!map.containsKey(key)) {
      return null;
    }
    final value = map[key];
    if (value is! BigInt) {
      _add(
        'schema',
        pointer(path, key),
        'an integer in canonical text was expected',
      );
      return null;
    }
    return value;
  }

  int? _small(Map<String, Object?> map, String key, String path) {
    final value = _integer(map, key, path);
    if (value == null) {
      return null;
    }
    if (value.isNegative || value > BigInt.from(0x7fffffff)) {
      _add(
        'schema',
        pointer(path, key),
        'an integer from 0 to 2147483647 was expected',
      );
      return null;
    }
    return value.toInt();
  }

  _RawType? _readType(Object? value, int index) {
    final path = pointer('/types', index);
    if (value is! Map<String, Object?>) {
      _add('schema', path, 'an object was expected');
      return null;
    }
    final entry = value['entry'];
    if (entry is! String ||
        !const {'object', 'enum', 'union'}.contains(entry)) {
      _add('schema', pointer(path, 'entry'), 'entry is object, enum or union');
      return null;
    }
    final keys = switch (entry) {
      'object' => {
        'name',
        'entry',
        'parent',
        'parameters',
        'abstract',
        'members',
        'description',
        'obsolete',
      },
      'enum' => {
        'name',
        'entry',
        'underlying',
        'flags',
        'members',
        'description',
        'obsolete',
      },
      _ => {'name', 'entry', 'members', 'cases', 'description', 'obsolete'},
    };
    final required = switch (entry) {
      'object' => {'name', 'entry', 'members'},
      'enum' => {'name', 'entry', 'underlying', 'members'},
      _ => {'name', 'entry', 'cases'},
    };
    final map = _object(value, path, keys, required);
    final name = _string(map!, 'name', path);
    if (name == null) {
      return null;
    }
    final raw = _RawType(index, entry, name, path)
      ..description = _string(map, 'description', path, nonEmpty: true)
      ..obsolete = _string(map, 'obsolete', path, nonEmpty: true);
    switch (entry) {
      case 'object':
        raw
          ..parentText = _typeText(map, 'parent', path)
          ..isAbstract = _trueOnly(map, 'abstract', path);
        final parameters = map['parameters'];
        if (map.containsKey('parameters')) {
          if (parameters is! List<Object?> || parameters.isEmpty) {
            _add(
              'schema',
              pointer(path, 'parameters'),
              'parameters is a non-empty array of names',
            );
          } else {
            raw.parameters = [
              for (var i = 0; i < parameters.length; i++)
                if (parameters[i] is String)
                  parameters[i]! as String
                else
                  () {
                    _add(
                      'schema',
                      pointer(pointer(path, 'parameters'), i),
                      'a name was expected',
                    );
                    return '';
                  }(),
            ];
          }
        }
        raw.members = _readMembers(map['members'], pointer(path, 'members'));
        raw.shapeFault = raw.members.length != _count(map['members']);
      case 'union':
        final members = map['members'];
        raw.members = map.containsKey('members')
            ? _readMembers(members, pointer(path, 'members'))
            : const [];
        raw.shapeFault =
            map.containsKey('members') && raw.members.length != _count(members);
        raw.cases = _readCases(map['cases'], pointer(path, 'cases'));
      default:
        final underlying = _string(map, 'underlying', path);
        if (underlying != null) {
          if (_enumUnderlying.contains(underlying)) {
            raw.underlying = underlying;
          } else {
            _add(
              'schema',
              pointer(path, 'underlying'),
              'underlying is an integer kind',
            );
          }
        }
        raw
          ..isFlags = _trueOnly(map, 'flags', path)
          ..values = _readEnumValues(map['members'], pointer(path, 'members'));
    }
    return raw;
  }

  int _count(Object? list) => list is List<Object?> ? list.length : -1;

  bool _trueOnly(Map<String, Object?> map, String key, String path) {
    if (!map.containsKey(key)) {
      return false;
    }
    if (map[key] != true) {
      _add('schema', pointer(path, key), '$key is true when present');
      return false;
    }
    return true;
  }

  String? _typeText(Map<String, Object?> map, String key, String path) {
    if (!map.containsKey(key)) {
      return null;
    }
    final value = map[key];
    if (value is! String ||
        value.isEmpty ||
        value.length > 4096 ||
        !_expressionChars.hasMatch(value)) {
      _add(
        'schema',
        pointer(path, key),
        'a type expression of 1 to 4096 characters of A-Z a-z 0-9 < > , was expected',
      );
      return null;
    }
    return value;
  }

  List<_RawMember> _readMembers(Object? value, String path) {
    if (value is! List<Object?>) {
      _add('schema', path, 'members is an array');
      return const [];
    }
    final members = <_RawMember>[];
    for (var i = 0; i < value.length; i++) {
      final memberPath = pointer(path, i);
      final map = _object(
        value[i],
        memberPath,
        {
          'name',
          'type',
          'position',
          'order',
          'description',
          'obsolete',
          'clientDefault',
        },
        {'name', 'type', 'position'},
      );
      if (map == null) {
        continue;
      }
      final name = _string(map, 'name', memberPath);
      final type = _typeText(map, 'type', memberPath);
      final position = _small(map, 'position', memberPath);
      final order = map.containsKey('order')
          ? _integer(map, 'order', memberPath)
          : null;
      final description = _string(
        map,
        'description',
        memberPath,
        nonEmpty: true,
      );
      final obsolete = _string(map, 'obsolete', memberPath, nonEmpty: true);
      final hasClientDefault = map.containsKey('clientDefault');
      final clientDefault = map['clientDefault'];
      if (name != null && type != null && position != null) {
        members.add(
          _RawMember(
            memberPath,
            name,
            type,
            position,
            order,
            description,
            obsolete,
            hasClientDefault: hasClientDefault,
            clientDefault: clientDefault,
          ),
        );
      }
    }
    return members;
  }

  List<_RawCase> _readCases(Object? value, String path) {
    if (value is! List<Object?> || value.isEmpty) {
      _add('schema', path, 'cases is a non-empty array');
      return const [];
    }
    final cases = <_RawCase>[];
    for (var i = 0; i < value.length; i++) {
      final casePath = pointer(path, i);
      final map = _object(
        value[i],
        casePath,
        {'id', 'type', 'tag'},
        {'id', 'type', 'tag'},
      );
      if (map == null) {
        continue;
      }
      final id = _string(map, 'id', casePath);
      final type = _string(map, 'type', casePath);
      final tag = _small(map, 'tag', casePath);
      if (id != null && type != null && tag != null) {
        cases.add(_RawCase(casePath, id, type, tag));
      }
    }
    return cases;
  }

  List<
    ({
      String path,
      String name,
      BigInt value,
      String? description,
      String? obsolete,
    })
  >
  _readEnumValues(Object? value, String path) {
    if (value is! List<Object?> || value.isEmpty) {
      _add('schema', path, 'members is a non-empty array');
      return const [];
    }
    final values =
        <
          ({
            String path,
            String name,
            BigInt value,
            String? description,
            String? obsolete,
          })
        >[];
    for (var i = 0; i < value.length; i++) {
      final memberPath = pointer(path, i);
      final map = _object(
        value[i],
        memberPath,
        {'name', 'value', 'description', 'obsolete'},
        {'name', 'value'},
      );
      if (map == null) {
        continue;
      }
      final name = _string(map, 'name', memberPath);
      final number = _integer(map, 'value', memberPath);
      final description = _string(
        map,
        'description',
        memberPath,
        nonEmpty: true,
      );
      final obsolete = _string(map, 'obsolete', memberPath, nonEmpty: true);
      if (name != null && number != null) {
        values.add((
          path: memberPath,
          name: name,
          value: number,
          description: description,
          obsolete: obsolete,
        ));
      }
    }
    return values;
  }

  List<RawService> _readServices(List<Object?>? services) {
    if (services == null) {
      return const [];
    }
    final result = <RawService>[];
    for (var i = 0; i < services.length; i++) {
      final parsed = _readService(services[i], pointer('/services', i));
      if (parsed != null) {
        result.add(parsed);
      }
    }
    return result;
  }

  RawService? _readService(Object? value, String path) {
    final map = _object(
      value,
      path,
      {
        'id',
        'pattern',
        'mount',
        'security',
        'hubs',
        'operations',
        'description',
        'obsolete',
      },
      {'id', 'hubs', 'operations'},
    );
    if (map == null) {
      return null;
    }
    final id = _patternString(
      map,
      'id',
      path,
      _serviceId,
      'a service id',
      code: 'invalid-name',
    );
    final hubsValue = map['hubs'];
    final operationsValue = map['operations'];
    if (hubsValue is! List<Object?>) {
      if (map.containsKey('hubs')) {
        _add('schema', pointer(path, 'hubs'), 'hubs is an array');
      }
    }
    if (operationsValue is! List<Object?>) {
      if (map.containsKey('operations')) {
        _add('schema', pointer(path, 'operations'), 'operations is an array');
      }
    }
    if (id == null) {
      return null;
    }
    return RawService(
      id: id,
      pattern: _string(map, 'pattern', path, nonEmpty: true),
      mount: _string(map, 'mount', path, nonEmpty: true),
      security: _readSecurity(map, path),
      hubs: [
        if (hubsValue is List<Object?>)
          for (var i = 0; i < hubsValue.length; i++)
            ?_readHub(hubsValue[i], pointer(pointer(path, 'hubs'), i)),
      ],
      operations: [
        if (operationsValue is List<Object?>)
          for (var i = 0; i < operationsValue.length; i++)
            ?_readOperation(
              operationsValue[i],
              pointer(pointer(path, 'operations'), i),
            ),
      ],
      description: _string(map, 'description', path, nonEmpty: true),
      obsolete: _string(map, 'obsolete', path, nonEmpty: true),
      path: path,
    );
  }

  RawHub? _readHub(Object? value, String path) {
    final map = _object(
      value,
      path,
      {
        'id',
        'pattern',
        'security',
        'record',
        'operations',
        'description',
        'obsolete',
      },
      {'id', 'pattern', 'operations'},
    );
    if (map == null) {
      return null;
    }
    final id = _patternString(
      map,
      'id',
      path,
      _serviceId,
      'a hub id',
      code: 'invalid-name',
    );
    final pattern = _string(map, 'pattern', path, nonEmpty: true);
    final operationsValue = map['operations'];
    if (operationsValue is! List<Object?> || operationsValue.isEmpty) {
      if (map.containsKey('operations')) {
        _add(
          'schema',
          pointer(path, 'operations'),
          'operations is a non-empty array',
        );
      }
    }
    if (id == null || pattern == null) {
      return null;
    }
    return RawHub(
      id: id,
      pattern: pattern,
      security: _readSecurity(map, path),
      record: map.containsKey('record')
          ? _readRecord(map['record'], pointer(path, 'record'))
          : null,
      operations: [
        if (operationsValue is List<Object?>)
          for (var i = 0; i < operationsValue.length; i++)
            ?_readOperation(
              operationsValue[i],
              pointer(pointer(path, 'operations'), i),
            ),
      ],
      description: _string(map, 'description', path, nonEmpty: true),
      obsolete: _string(map, 'obsolete', path, nonEmpty: true),
      path: path,
    );
  }

  /// The `record` of a hub: a present value that is not an object is `schema`, and a null is not absent.
  RecordDecl? _readRecord(Object? value, String path) {
    final map = _object(value, path, {'type', 'patch'}, {'type', 'patch'});
    if (map == null) {
      return null;
    }
    final type = _patternString(
      map,
      'type',
      path,
      _typeName,
      'a type name',
      code: 'invalid-type-name',
    );
    final patch = _patternString(
      map,
      'patch',
      path,
      _typeName,
      'a type name',
      code: 'invalid-type-name',
    );
    if (type == null || patch == null) {
      return null;
    }
    return RecordDecl(type: type, patch: patch);
  }

  /// The `security` of a service or a hub: absent is none, and a present value that is not an object is `schema`.
  SecurityDecl? _readSecurity(Map<String, Object?> owner, String ownerPath) {
    if (!owner.containsKey('security')) {
      return null;
    }
    final path = pointer(ownerPath, 'security');
    final map = _object(owner['security'], path, {'roles'}, {'roles'});
    if (map == null) {
      return null;
    }
    final rolesValue = map['roles'];
    if (rolesValue is! List<Object?>) {
      if (map.containsKey('roles')) {
        _add('schema', pointer(path, 'roles'), 'roles is an array');
      }
      return null;
    }
    final roles = <String>[];
    final seen = <String>{};
    for (var i = 0; i < rolesValue.length; i++) {
      final role = rolesValue[i];
      if (role is! String || !_roleName.hasMatch(role)) {
        _add(
          'invalid-name',
          pointer(pointer(path, 'roles'), i),
          'a role name was expected',
        );
        continue;
      }
      if (!seen.add(role)) {
        _add('schema', pointer(path, 'roles'), 'roles are unique');
      }
      roles.add(role);
    }
    return SecurityDecl(roles: roles);
  }

  /// The one form of the anonymous marker (OT-CAT-120): the `security` of an operation holds the one key
  /// `anonymous`, and its value is `true`. Returns whether the operation is anonymous; an operation without
  /// `security` is not.
  bool _readAnonymous(Map<String, Object?> operation, String path) {
    if (!operation.containsKey('security')) {
      return false;
    }
    final securityPath = pointer(path, 'security');
    final map = _object(
      operation['security'],
      securityPath,
      {'anonymous'},
      {'anonymous'},
    );
    if (map == null || !map.containsKey('anonymous')) {
      return false;
    }
    if (map['anonymous'] != true) {
      _add(
        'schema',
        pointer(securityPath, 'anonymous'),
        'anonymous is true: an operation that is not anonymous has no security (OT-CAT-120)',
      );
      return false;
    }
    return true;
  }

  RawOperation? _readOperation(Object? value, String path) {
    final map = _object(
      value,
      path,
      {
        'name',
        'pattern',
        'shape',
        'method',
        'transports',
        'parameters',
        'request',
        'response',
        'problems',
        'security',
        'summary',
        'description',
        'obsolete',
      },
      {
        'name',
        'pattern',
        'shape',
        'method',
        'transports',
        'parameters',
        'response',
        'problems',
      },
    );
    if (map == null) {
      return null;
    }
    final name = _patternString(
      map,
      'name',
      path,
      _typeName,
      'an operation name',
      code: 'invalid-name',
    );
    if (!map.containsKey('pattern') || map['pattern'] is! String) {
      if (map.containsKey('pattern')) {
        _add('schema', pointer(path, 'pattern'), 'a string was expected');
      }
    }
    final pattern = map['pattern'] is String ? map['pattern']! as String : '';
    final shape = _enumString(map, 'shape', path, _operationShapes);
    final method = _enumString(map, 'method', path, _httpMethods);
    // An absent key is `schema` at the operation (it is required); a present one is read, and a null is not absent.
    final transports = map.containsKey('transports')
        ? _readTransports(map['transports'], pointer(path, 'transports'))
        : const <String>[];
    final parameters = map.containsKey('parameters')
        ? _readPathParameters(map['parameters'], pointer(path, 'parameters'))
        : const <RawPathParameter>[];
    final response = _typeText(map, 'response', path);
    final problems = map.containsKey('problems')
        ? _readProblems(map['problems'], pointer(path, 'problems'))
        : const <int>[];
    final anonymous = _readAnonymous(map, path);
    if (name == null || shape == null || method == null || response == null) {
      return null;
    }
    return RawOperation(
      name: name,
      pattern: pattern,
      shape: shape,
      method: method,
      transports: transports,
      parameters: parameters,
      requestText: _typeText(map, 'request', path),
      responseText: response,
      problems: problems,
      summary: _string(map, 'summary', path, nonEmpty: true),
      description: _string(map, 'description', path, nonEmpty: true),
      obsolete: _string(map, 'obsolete', path, nonEmpty: true),
      anonymous: anonymous,
      path: path,
    );
  }

  List<String> _readTransports(Object? value, String path) {
    if (value is! List<Object?> || value.isEmpty) {
      _add('schema', path, 'transports is a non-empty array');
      return const [];
    }
    final transports = <String>[];
    final seen = <String>{};
    for (var i = 0; i < value.length; i++) {
      final item = value[i];
      if (item is! String || !_transportNames.contains(item)) {
        _add(
          'schema',
          pointer(path, i),
          'a transport is rest, websocket or webtransport',
        );
        continue;
      }
      if (!seen.add(item)) {
        _add('invalid-transports', path, 'transports are unique');
      }
      transports.add(item);
    }
    return transports;
  }

  List<int> _readProblems(Object? value, String path) {
    if (value is! List<Object?>) {
      _add('schema', path, 'problems is an array');
      return const [];
    }
    final problems = <int>[];
    final seen = <int>{};
    for (var i = 0; i < value.length; i++) {
      final item = value[i];
      if (item is! BigInt ||
          item > BigInt.from(0x7fffffff) ||
          !_problemStatuses.contains(item.toInt())) {
        _add(
          'schema',
          pointer(path, i),
          'a problem status is 400, 401, 403, 404, 409, 413, 422, 429 or 503',
        );
        continue;
      }
      final status = item.toInt();
      if (!seen.add(status)) {
        _add('schema', path, 'problems are unique');
      }
      problems.add(status);
    }
    return problems;
  }

  List<RawPathParameter> _readPathParameters(Object? value, String path) {
    if (value is! List<Object?>) {
      _add('schema', path, 'parameters is an array');
      return const [];
    }
    final parameters = <RawPathParameter>[];
    for (var i = 0; i < value.length; i++) {
      final itemPath = pointer(path, i);
      final map = _object(
        value[i],
        itemPath,
        {'name', 'type', 'description'},
        {'name', 'type'},
      );
      if (map == null) {
        continue;
      }
      final name = _patternString(
        map,
        'name',
        itemPath,
        _wireName,
        'a path parameter name',
        code: 'invalid-name',
      );
      final type = _typeText(map, 'type', itemPath);
      if (name == null || type == null) {
        continue;
      }
      parameters.add(
        RawPathParameter(
          name: name,
          typeText: type,
          description: _string(map, 'description', itemPath, nonEmpty: true),
        ),
      );
    }
    return parameters;
  }

  String? _patternString(
    Map<String, Object?> map,
    String key,
    String path,
    RegExp pattern,
    String expected, {
    String code = 'schema',
  }) {
    final value = _string(map, key, path, nonEmpty: true);
    if (value == null) {
      return null;
    }
    if (!pattern.hasMatch(value)) {
      _add(code, pointer(path, key), '$expected was expected');
      return null;
    }
    return value;
  }

  String? _enumString(
    Map<String, Object?> map,
    String key,
    String path,
    Set<String> allowed,
  ) {
    final value = _string(map, key, path);
    if (value == null) {
      return null;
    }
    if (!allowed.contains(value)) {
      _add(
        'schema',
        pointer(path, key),
        '$key is one of ${allowed.join(', ')}',
      );
      return null;
    }
    return value;
  }

  List<(TypeRef, String)> _serviceTypeRoots(List<RawService> services) {
    final roots = <(TypeRef, String)>[];
    void addText(String? text, String path) {
      if (text == null) {
        return;
      }
      final type = _resolve(text, path, const {});
      if (type != null) {
        roots.add((type, path));
      }
    }

    for (final service in services) {
      for (final operation in service.operations) {
        addText(operation.requestText, pointer(operation.path, 'request'));
        addText(operation.responseText, pointer(operation.path, 'response'));
        for (var i = 0; i < operation.parameters.length; i++) {
          addText(
            operation.parameters[i].typeText,
            '${pointer(pointer(operation.path, 'parameters'), i)}/type',
          );
        }
      }
      for (final hub in service.hubs) {
        for (final operation in hub.operations) {
          addText(operation.requestText, pointer(operation.path, 'request'));
          addText(operation.responseText, pointer(operation.path, 'response'));
          for (var i = 0; i < operation.parameters.length; i++) {
            addText(
              operation.parameters[i].typeText,
              '${pointer(pointer(operation.path, 'parameters'), i)}/type',
            );
          }
        }
      }
    }
    return roots;
  }

  // ---- rules ----

  late Map<String, _RawType> _byName;

  Catalog? _check(
    List<_RawType> types,
    String title,
    String apiVersion,
    String format,
    List<Object?>? servicesJson,
  ) {
    _byName = {};
    final seen = <String, String>{};
    final folded = <String, String>{};
    for (final t in types) {
      final namePath = pointer(t.path, 'name');
      if (!_typeName.hasMatch(t.name)) {
        _add(
          'invalid-type-name',
          namePath,
          'a type name matches ^[A-Z][A-Za-z0-9]*\$',
        );
        continue;
      }
      if (seen.containsKey(t.name)) {
        _add(
          'duplicate-type-name',
          namePath,
          'the type name ${t.name} is declared twice',
        );
        continue;
      }
      seen[t.name] = t.name;
      final key = t.name.toLowerCase();
      if (folded.containsKey(key)) {
        _add(
          'name-case-collision',
          namePath,
          '${t.name} differs from ${folded[key]} only in case',
        );
      }
      folded[key] = t.name;
      if (t.name == 'Function') {
        _add(
          'reserved-word',
          namePath,
          'Function is a built-in identifier of Dart and cannot be declared as a type',
        );
      } else if (reservedTypeNames.contains(t.name) ||
          generatedLibraryNames.contains(t.name)) {
        _add(
          'reserved-type-name',
          namePath,
          'generated code uses ${t.name} unqualified',
        );
      }
      _byName[t.name] = t;
    }
    _checkGeneratedNames(types);

    final decls = <String, TypeDecl>{};
    final parents = <String, DeclRef?>{};
    final memberTypes = <String, Map<_RawMember, TypeRef?>>{};
    for (final t in types) {
      if (_byName[t.name] != t) {
        continue;
      }
      switch (t.entry) {
        case 'object':
          _resolveObject(t, parents, memberTypes);
        case 'union':
          _resolveMembers(t, const {}, memberTypes);
      }
    }
    _checkParents(types, parents);
    _buildChains(types, parents);
    for (final t in types) {
      if (_byName[t.name] != t || t.isEnum) {
        continue;
      }
      _checkMembers(t, memberTypes);
    }
    for (final t in types) {
      if (_byName[t.name] == t && !t.isEnum && !t.shapeFault) {
        _checkPositions(t);
      }
    }
    for (final t in types) {
      if (_byName[t.name] != t) {
        continue;
      }
      if (t.isEnum) {
        _checkEnum(t);
      } else if (t.isUnion) {
        _checkUnion(t);
      }
    }
    _checkSubtypesAreCases(types);
    _checkParameters(types);
    _checkClientDefaults(types, memberTypes);
    final beforeServices = _findings.length;
    final rawServices = _readServices(servicesJson);
    var uses = const <DeclRef>[];
    var services = const <ServiceDecl>[];
    // CatalogCheck returns after schema and free-text faults and does not run
    // ServiceRules. A clientDefault finding is a later rule: services still run.
    if (_findings.length == beforeServices) {
      final extraRoots = _serviceTypeRoots(rawServices);
      uses = _closeGenerics(types, parents, memberTypes, extraRoots);
      for (final t in types) {
        if (_byName[t.name] != t) {
          continue;
        }
        if (!t.isEnum) {
          final resolved = memberTypes[t.name];
          if (resolved == null || t.members.any((m) => resolved[m] == null)) {
            continue;
          }
        }
        decls[t.name] = _decl(
          t,
          parents[t.name],
          memberTypes[t.name] ?? const {},
        );
      }
      services = ServiceRules(
        _add,
        (text, path) => _resolve(text, path, const {}),
        (name) => decls[name],
        decls.keys,
      ).run(rawServices);
      _checkClientDefaultReach(types, parents, memberTypes, services, uses);
    }
    if (_findings.isNotEmpty) {
      return null;
    }
    return Catalog(
      title: title,
      apiVersion: apiVersion,
      format: format,
      types: [for (final t in types) decls[t.name]!],
      services: services,
      closedUses: uses,
    );
  }

  TypeDecl _decl(
    _RawType t,
    DeclRef? parent,
    Map<_RawMember, TypeRef?> memberTypes,
  ) {
    List<MemberDecl> members() => [
      for (final m in t.members)
        MemberDecl(
          name: m.name,
          type: memberTypes[m]!,
          position: m.position,
          order: m.order?.toInt(),
          description: m.description,
          obsolete: m.obsolete,
          path: m.path,
          hasClientDefault: m.hasClientDefault,
          clientDefault: m.clientDefault,
        ),
    ];
    switch (t.entry) {
      case 'object':
        return ObjectDecl(
          name: t.name,
          description: t.description,
          obsolete: t.obsolete,
          path: t.path,
          parent: parent,
          parameters: t.parameters,
          isAbstract: t.isAbstract,
          members: members(),
        );
      case 'union':
        return UnionDecl(
          name: t.name,
          description: t.description,
          obsolete: t.obsolete,
          path: t.path,
          members: members(),
          cases: [
            for (final c in t.cases)
              UnionCase(id: c.id, type: c.type, tag: c.tag),
          ],
        );
      default:
        return EnumDecl(
          name: t.name,
          description: t.description,
          obsolete: t.obsolete,
          path: t.path,
          underlying: t.underlying,
          isFlags: t.isFlags,
          // The declared values are unordered in the catalog: ascending by value (then name) is the one order of the output.
          values: [
            for (final v in t.values)
              EnumValue(
                name: v.name,
                value: v.value,
                description: v.description,
                obsolete: v.obsolete,
              ),
          ]..sort(_byValueThenName),
        );
    }
  }

  /// Two declarations of one Dart name: a type and the codec or mapper of another type, or two snake-case file names.
  void _checkGeneratedNames(List<_RawType> types) {
    final taken = <String, String>{};
    final files = <String, String>{};
    // How many declared types have a name of these letters, in any case.
    final byLowerName = <String, int>{};
    for (final t in types) {
      if (_byName[t.name] == t) {
        byLowerName.update(
          t.name.toLowerCase(),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
      }
    }
    for (final t in types) {
      if (_byName[t.name] != t) {
        continue;
      }
      final namePath = pointer(t.path, 'name');
      for (final suffix in ['', ...generatedNameSuffixes]) {
        final derived = '${t.name}$suffix';
        final owner = taken[derived];
        if (owner != null && owner != t.name) {
          _add(
            'generated-name-collision',
            namePath,
            'the generated name $derived of ${t.name} is also generated for $owner',
          );
        }
        taken[derived] = t.name;
      }
      final file = snakeCase(t.name);
      final fileOwner = files[file];
      final caseCollides = byLowerName[t.name.toLowerCase()]! > 1;
      if (fileOwner != null && fileOwner != t.name && !caseCollides) {
        _add(
          'generated-name-collision',
          namePath,
          'the file $file.dart of ${t.name} is also the file of $fileOwner',
        );
      }
      files[file] = t.name;
    }
  }

  void _checkParameters(List<_RawType> types) {
    for (final t in types) {
      if (!t.isObject || t.parameters.isEmpty) {
        continue;
      }
      final path = pointer(t.path, 'parameters');
      final seen = <String>{};
      for (var i = 0; i < t.parameters.length; i++) {
        final p = t.parameters[i];
        if (!_typeName.hasMatch(p)) {
          _add(
            'invalid-name',
            pointer(path, i),
            'a type parameter matches ^[A-Z][A-Za-z0-9]*\$',
          );
        } else if (!seen.add(p)) {
          _add(
            'duplicate-parameter',
            path,
            'the type parameter $p is declared twice',
          );
        } else if (_byName.containsKey(p) || catalogKinds.contains(p)) {
          _add(
            'parameter-shadows-type',
            path,
            'the type parameter $p is also a type name',
          );
        } else if (p == 'Function') {
          _add(
            'reserved-type-parameter-name',
            pointer(path, i),
            'Function is a built-in identifier of Dart and cannot be a type parameter (OT-CAT-094)',
          );
        } else if (reservedTypeNames.contains(p) ||
            generatedLibraryNames.contains(p) ||
            dartCoreTypeNames.contains(p)) {
          _add(
            'reserved-type-parameter-name',
            pointer(path, i),
            'the type parameter $p would hide a type that the generated code uses (OT-CAT-094)',
          );
        }
      }
    }
  }

  /// OT-CAT-110: a `clientDefault` is one constant of an eligible slot. OT-CAT-111 (request-only
  /// reachability) is [_checkClientDefaultReach], after the services are read.
  void _checkClientDefaults(
    List<_RawType> types,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
  ) {
    final unionNames = {
      for (final t in types)
        if (_byName[t.name] == t && t.isUnion) t.name,
    };
    final caseNames = {
      for (final t in types)
        if (_byName[t.name] == t && t.isUnion)
          for (final c in t.cases) c.type,
    };
    for (final t in types) {
      if (_byName[t.name] != t || t.isEnum) {
        continue;
      }
      final resolved = memberTypes[t.name];
      if (resolved == null) {
        continue;
      }
      for (final m in t.members) {
        if (!m.hasClientDefault) {
          continue;
        }
        _checkClientDefault(t, m, resolved[m], unionNames, caseNames);
      }
    }
  }

  void _checkClientDefault(
    _RawType owner,
    _RawMember member,
    TypeRef? type,
    Set<String> unionNames,
    Set<String> caseNames,
  ) {
    final path = pointer(member.path, 'clientDefault');
    final label = "'${owner.name}.${member.name}'";
    if (unionNames.contains(owner.name) || caseNames.contains(owner.name)) {
      _add(
        'client-default-ineligible',
        path,
        '$label is a member of a union or of a union case, and a client default stops at the case constructor, so it is not eligible in v1 (OT-CAT-110)',
      );
      return;
    }
    if (type == null) {
      return;
    }
    var core = type;
    var nullable = false;
    if (core is NullableRef) {
      nullable = true;
      core = core.item;
    }
    final slot = _clientDefaultSlot(core);
    if (slot == null) {
      _add(
        'client-default-ineligible',
        path,
        '$label is not a slot a client default can carry: clientDefault is a boolean, an integer, a plain enum integer, a string, or null of one of those, and not a flags member (OT-CAT-110)',
      );
      return;
    }
    final value = member.clientDefault;
    if (value is List || value is Map) {
      _add(
        'client-default-not-constant',
        path,
        '$label clientDefault is a collection or an object, not a constant of the slot (OT-CAT-110)',
      );
      return;
    }
    if (value == null) {
      if (!nullable) {
        _add(
          'client-default-missing',
          path,
          '$label is marked with clientDefault and the value is null, and the member is not nullable, so there is no constant default (OT-CAT-110)',
        );
      }
      return;
    }
    switch (slot) {
      case _BoolSlot():
        if (value is! bool) {
          _clientDefaultKind(label, path, value, 'a boolean');
        }
      case _IntSlot(:final kind):
        if (value is NonIntegerNumber) {
          _nonCanonicalNumber(path);
          return;
        }
        if (value is! BigInt) {
          _clientDefaultKind(label, path, value, '${_article(kind)} $kind');
          return;
        }
        final range = _enumRange(kind);
        if (range != null && (value < range.$1 || value > range.$2)) {
          _add(
            'client-default-range',
            path,
            '$label clientDefault $value is outside the range of $kind (${range.$1} to ${range.$2}) (OT-CAT-110)',
          );
        }
      case _StringSlot():
        if (value is! String) {
          _clientDefaultKind(label, path, value, 'a string');
          return;
        }
        // OT-CAT-110: only an eligible string slot has its text judged (OT-CAT-011).
        final bad = invalidText(
          value,
          maxUnits: _maxTitleUnits,
          singleLine: true,
          allowTab: false,
        );
        if (bad != null) {
          _add(
            'invalid-text',
            path,
            'the text of clientDefault is refused: $bad (OT-CAT-011)',
          );
        }
      case _EnumSlot(:final decl):
        if (value is NonIntegerNumber) {
          _nonCanonicalNumber(path);
          return;
        }
        if (value is! BigInt) {
          _clientDefaultKind(label, path, value, 'an integer of ${decl.name}');
          return;
        }
        final range = _enumRange(decl.underlying);
        if (range != null && (value < range.$1 || value > range.$2)) {
          _add(
            'client-default-range',
            path,
            '$label clientDefault $value is outside the range of ${decl.underlying} (${range.$1} to ${range.$2}) (OT-CAT-110)',
          );
          return;
        }
        if (!_enumValueSets
            .putIfAbsent(decl, () => {for (final v in decl.values) v.value})
            .contains(value)) {
          _add(
            'client-default-undeclared',
            path,
            '$label clientDefault $value is not a declared value of ${decl.name} (OT-CAT-110)',
          );
        }
    }
  }

  _ClientDefaultSlot? _clientDefaultSlot(TypeRef core) {
    switch (core) {
      case KindRef(:final kind) when kind == 'boolean':
        return const _BoolSlot();
      case KindRef(:final kind) when _integerKinds.contains(kind):
        return _IntSlot(kind);
      case KindRef(:final kind) when kind == 'string':
        return const _StringSlot();
      case DeclRef(:final name, :final args) when args.isEmpty:
        final decl = _byName[name];
        if (decl != null && decl.isEnum && !decl.isFlags) {
          return _EnumSlot(decl);
        }
        return null;
      default:
        return null;
    }
  }

  /// catalog.md section 1: a number that is not a canonical integer (a fraction, an exponent, `-0`) is
  /// `schema`, as `_integer` reports it for `position` and an enum `value` (issue 26).
  void _nonCanonicalNumber(String path) {
    _add('schema', path, 'an integer in canonical text was expected');
  }

  void _clientDefaultKind(
    String label,
    String path,
    Object value,
    String expected,
  ) {
    _add(
      'client-default-kind',
      path,
      '$label clientDefault is a ${_clientDefaultShape(value)}, not $expected (OT-CAT-110)',
    );
  }

  String _clientDefaultShape(Object value) => switch (value) {
    bool() => 'boolean',
    BigInt() || NonIntegerNumber() => 'number',
    String() => 'string',
    _ => 'value',
  };

  String _article(String word) => 'aeiouAEIOU'.contains(word[0]) ? 'an' : 'a';

  /// OT-CAT-111: a `clientDefault` is allowed only on a type reachable from a request and not from a read.
  void _checkClientDefaultReach(
    List<_RawType> types,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
    List<ServiceDecl> services,
    List<DeclRef> closedUses,
  ) {
    final marked = <({_RawType owner, _RawMember member})>[];
    for (final t in types) {
      if (_byName[t.name] != t || t.isEnum) {
        continue;
      }
      for (final m in t.members) {
        if (m.hasClientDefault) {
          marked.add((owner: t, member: m));
        }
      }
    }
    if (marked.isEmpty) {
      return;
    }
    final walk = _ReachWalk(_byName, parents, memberTypes);
    for (final service in services) {
      service.operations.forEach(walk.consider);
      for (final hub in service.hubs) {
        final record = hub.record;
        if (record != null) {
          walk
            ..rootName(record.patch, request: true)
            ..rootName(record.type, request: false);
        }
        hub.operations.forEach(walk.consider);
      }
    }
    for (final use in closedUses) {
      walk.walk(use, asValue: true, request: false, depth: 0);
    }
    if (walk.limited) {
      _add(
        'generic-instantiation-limit',
        '/types',
        'the client-default reachability walk hit its bound and stopped, so every clientDefault is treated as reachable from a read (OT-CAT-111)',
      );
      for (final t in types) {
        if (t.isObject || t.isUnion) {
          walk.readNames.add(t.name);
        }
      }
    }
    for (final item in marked) {
      final path = pointer(item.member.path, 'clientDefault');
      final label = "'${item.owner.name}.${item.member.name}'";
      if (walk.readNames.contains(item.owner.name)) {
        _add(
          'client-default-on-read',
          path,
          "$label has a clientDefault and '${item.owner.name}' is reachable from a response, a push, a record, or a closed use, so a generated client would hide a missing member (OT-CAT-111)",
        );
      } else if (!walk.requestNames.contains(item.owner.name)) {
        _add(
          'client-default-not-request',
          path,
          "$label has a clientDefault and '${item.owner.name}' is not reachable from a request or a parameter (OT-CAT-111)",
        );
      }
    }
  }

  // ---- type expressions ----

  _RawExpr? _parseExpression(String text) {
    var index = 0;
    _RawExpr? parse() {
      final start = index;
      while (index < text.length &&
          RegExp(r'[A-Za-z0-9]').hasMatch(text[index])) {
        index++;
      }
      final name = text.substring(start, index);
      if (name.isEmpty || !RegExp(r'^[A-Za-z]').hasMatch(name)) {
        return null;
      }
      final args = <_RawExpr>[];
      if (index < text.length && text[index] == '<') {
        index++;
        while (true) {
          final arg = parse();
          if (arg == null) {
            return null;
          }
          args.add(arg);
          if (index < text.length && text[index] == ',') {
            index++;
            continue;
          }
          if (index < text.length && text[index] == '>') {
            index++;
            break;
          }
          return null;
        }
      }
      return _RawExpr(name, args);
    }

    final result = parse();
    return result == null || index != text.length ? null : result;
  }

  /// Resolves the type expression [text] at [path]. [params] are the type parameters in scope. Findings are added at
  /// [path]; null means a finding was added.
  TypeRef? _resolve(String text, String path, Set<String> params) {
    final raw = _parseExpression(text);
    if (raw == null) {
      _add('invalid-type-expression', path, 'not a type expression: $text');
      return null;
    }
    final resolved = _resolveRaw(raw, path, params);
    return resolved == null ? null : _withinDepth(resolved, path);
  }

  /// A type expression nests at most [_maxNesting] collections and generic uses: a value nested deeper can never be
  /// read (OT-WIRE-600), and the generated code for it would only grow.
  TypeRef? _withinDepth(TypeRef type, String path) {
    if (_nesting(type) > _maxNesting) {
      _add(
        'type-nesting-too-deep',
        path,
        'the type nests more than $_maxNesting collections and generic uses, the depth no value can have (OT-WIRE-600)',
      );
      return null;
    }
    return type;
  }

  TypeRef? _resolveRaw(_RawExpr e, String path, Set<String> params) {
    final name = e.name;
    if (_bannedKinds.contains(name)) {
      _add('banned-kind', path, '$name is not a kind of the catalog');
      return null;
    }
    switch (name) {
      case 'list' || 'nullable':
        if (e.args.length != 1) {
          _add('arity-mismatch', path, '$name takes one type argument');
          return null;
        }
        final inner = _resolveRaw(e.args.single, path, params);
        if (inner == null) {
          return null;
        }
        if (name == 'list') {
          return ListRef(inner);
        }
        return _nullable(inner, path);
      case 'map':
        if (e.args.length == 1) {
          final value = _resolveRaw(e.args.single, path, params);
          return value == null ? null : MapRef(value, uuidKey: false);
        }
        if (e.args.length == 2) {
          final key = e.args.first;
          if (key.args.isEmpty && key.name == 'string') {
            _add(
              'non-canonical-type-expression',
              path,
              'a map with string keys is map<V>, not map<string,V>',
            );
            return null;
          }
          if (key.args.isNotEmpty || key.name != 'uuid') {
            _add(
              'invalid-map-key',
              path,
              'a map key is string (map<V>) or uuid (map<uuid,V>)',
            );
            return null;
          }
          final value = _resolveRaw(e.args.last, path, params);
          return value == null ? null : MapRef(value, uuidKey: true);
        }
        _add('arity-mismatch', path, 'map takes one or two type arguments');
        return null;
    }
    if (catalogKinds.contains(name)) {
      if (e.args.isNotEmpty) {
        _add('arity-mismatch', path, '$name takes no type arguments');
        return null;
      }
      return KindRef(name);
    }
    if (params.contains(name)) {
      if (e.args.isNotEmpty) {
        _add(
          'arity-mismatch',
          path,
          'the type parameter $name takes no type arguments',
        );
        return null;
      }
      return ParamRef(name);
    }
    final declared = _byName[name];
    if (declared == null) {
      _add('unknown-type', path, 'there is no type $name');
      return null;
    }
    final expected = declared.isObject ? declared.parameters.length : 0;
    if (e.args.length != expected) {
      _add(
        'arity-mismatch',
        path,
        '$name takes $expected type arguments, not ${e.args.length}',
      );
      return null;
    }
    final args = <TypeRef>[];
    for (final a in e.args) {
      final arg = _resolveRaw(a, path, params);
      if (arg == null) {
        return null;
      }
      args.add(arg);
    }
    if (declared.isObject && declared.isAbstract) {
      _add('abstract-type-used', path, '$name is abstract and has no value');
      return null;
    }
    for (final arg in args) {
      if (_isCollection(arg)) {
        _add(
          'generic-argument-is-collection',
          path,
          'a closed generic takes no list, map or bytes as a type argument: $arg is one; wrap it in an object type',
        );
        return null;
      }
    }
    return DeclRef(name, args);
  }

  /// Whether [t] is a collection (a list, a map or bytes, also under `nullable`).
  bool _isCollection(TypeRef t) => switch (t) {
    ListRef() || MapRef() => true,
    KindRef(:final kind) => kind == 'bytes',
    NullableRef(:final item) => _isCollection(item),
    _ => false,
  };

  TypeRef? _nullable(TypeRef inner, String path) {
    if (inner is ParamRef) {
      _add(
        'nullable-type-parameter',
        path,
        'nullable<${inner.name}> wraps a type parameter; write the nullable in the argument (OT-CAT-055)',
      );
      return NullableRef(inner);
    }
    if (inner is NullableRef) {
      _add('nested-nullable', path, 'nullable does not nest');
      return null;
    }
    if (inner is KindRef && inner.kind == 'json') {
      _add('redundant-nullable', path, 'a json slot holds null itself');
      return null;
    }
    return NullableRef(inner);
  }

  void _resolveObject(
    _RawType t,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
  ) {
    final params = t.parameters.toSet();
    if (!t.parameters.every(_typeName.hasMatch)) {
      // An invalid parameter name is the one finding; its members cannot be resolved against it.
      memberTypes[t.name] = {for (final m in t.members) m: null};
      return;
    }
    final parentText = t.parentText;
    if (parentText != null) {
      parents[t.name] = _resolveParent(
        t,
        parentText,
        pointer(t.path, 'parent'),
        params,
      );
    }
    _resolveMembers(t, params, memberTypes);
  }

  DeclRef? _resolveParent(
    _RawType child,
    String text,
    String path,
    Set<String> params,
  ) {
    final raw = _parseExpression(text);
    if (raw == null) {
      _add('invalid-type-expression', path, 'not a type expression: $text');
      return null;
    }
    final parent = _byName[raw.name];
    if (catalogKinds.contains(raw.name) ||
        const {'list', 'map', 'nullable'}.contains(raw.name)) {
      _add('parent-not-object', path, '${raw.name} is not an object type');
      return null;
    }
    if (parent == null) {
      if (_bannedKinds.contains(raw.name)) {
        _add('banned-kind', path, '${raw.name} is not a kind of the catalog');
      } else {
        _add('unknown-type', path, 'there is no type ${raw.name}');
      }
      return null;
    }
    if (parent.isEnum) {
      _add('parent-not-object', path, '${raw.name} is an enum');
      return null;
    }
    final expected = parent.isObject ? parent.parameters.length : 0;
    if (raw.args.length != expected) {
      _add(
        'arity-mismatch',
        path,
        '${raw.name} takes $expected type arguments, not ${raw.args.length}',
      );
      return null;
    }
    final args = <TypeRef>[];
    for (final a in raw.args) {
      final arg = _resolveRaw(a, path, params);
      if (arg == null) {
        return null;
      }
      args.add(arg);
    }
    if (args.any(_isCollection)) {
      _add(
        'generic-argument-is-collection',
        path,
        'a closed generic takes no list, map or bytes as a type argument; wrap it in an object type',
      );
      return null;
    }
    if (parent.isObject && !parent.isAbstract) {
      _add(
        'parent-not-abstract',
        path,
        '${raw.name} is a base type and must be abstract',
      );
    }
    final use = DeclRef(raw.name, args);
    return _withinDepth(use, path) == null ? null : use;
  }

  void _resolveMembers(
    _RawType t,
    Set<String> params,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
  ) {
    memberTypes[t.name] = {
      for (final m in t.members)
        m: _resolve(m.typeText, pointer(m.path, 'type'), params),
    };
  }

  // ---- chains ----

  /// `parent-cycle` at every type that is its own ancestor. Each type has one parent, so the walks share what they
  /// have visited: a walk that comes upon a name of an earlier walk stops (a cycle it leads into was found there),
  /// and one that comes upon a name of its own walk has found a cycle, whose names are those from there on. The
  /// work is linear in the number of types.
  void _checkParents(List<_RawType> types, Map<String, DeclRef?> parents) {
    bool hasParent(_RawType t) =>
        _byName[t.name] == t && t.isObject && t.parentText != null;
    final walkOf = <String, int>{};
    final cyclic = <String>{};
    var walk = 0;
    for (final t in types) {
      if (!hasParent(t)) {
        continue;
      }
      walk++;
      String? name = t.name;
      while (name != null) {
        final earlier = walkOf[name];
        if (earlier != null) {
          if (earlier == walk) {
            var onCycle = name;
            do {
              cyclic.add(onCycle);
              onCycle = parents[onCycle]!.name;
            } while (onCycle != name);
          }
          break;
        }
        walkOf[name] = walk;
        name = parents[name]?.name;
      }
    }
    for (final t in types) {
      if (hasParent(t) && cyclic.contains(t.name)) {
        _add(
          'parent-cycle',
          pointer(t.path, 'parent'),
          '${t.name} is its own ancestor',
        );
      }
    }
  }

  /// Finds the chain of every type once, parent first, for the checks that ask about it. A type with a cycle in its
  /// parents, or an unresolved parent, or a parent chain that leads into one, has no chain: it is never reached from a
  /// top of a chain. A union and an enum end a chain, so each is the top of the chains below it.
  void _buildChains(List<_RawType> types, Map<String, DeclRef?> parents) {
    final aboveOf = <_RawType, _RawType>{};
    final below = <_RawType, List<_RawType>>{};
    final tops = <_RawType>[];
    for (final t in types) {
      if (_byName[t.name] != t) {
        continue;
      }
      if (!t.isObject || t.parentText == null) {
        tops.add(t);
        continue;
      }
      final parent = parents[t.name];
      if (parent == null) {
        continue;
      }
      final above = _byName[parent.name];
      if (above == null) {
        tops.add(t);
      } else {
        aboveOf[t] = above;
        below.putIfAbsent(above, () => []).add(t);
      }
    }
    // The wire names on the path from the top to the type being entered, counted.
    final onPath = <String, int>{};
    final stack = <(_RawType, bool)>[
      for (final top in tops.reversed) (top, false),
    ];
    while (stack.isNotEmpty) {
      final (t, leaving) = stack.removeLast();
      if (leaving) {
        for (final m in t.members) {
          onPath[m.name] = onPath[m.name]! - 1;
        }
        continue;
      }
      final above = aboveOf[t];
      final aboveFacts = above == null ? null : _chains[above];
      final offset = aboveFacts?.childOffset ?? 0;
      final facts = _ChainFacts(
        above,
        aboveFacts?.root ?? t,
        offset,
        offset + _rankedMemberCount(t),
      );
      for (final m in t.members) {
        final seen = onPath[m.name] ?? 0;
        if (seen > 0) {
          facts.duplicates.add(m);
        }
        onPath[m.name] = seen + 1;
      }
      _chains[t] = facts;
      _chainOrder.add(t);
      stack.add((t, true));
      for (final child in below[t] ?? const <_RawType>[]) {
        stack.add((child, false));
      }
    }
  }

  /// The members of a level that have a rank: those whose order is not negative.
  int _rankedMemberCount(_RawType t) =>
      t.members.where((m) => m.order == null || !m.order!.isNegative).length;

  /// The types with a chain in which a level has a fault in its members, or a shape fault.
  Set<_RawType> _faultyChainTypes() => _faultyChains ??= () {
    final faulty = <_RawType>{};
    for (final t in _chainOrder) {
      final above = _chains[t]!.above;
      if (t.shapeFault ||
          _memberFaults.contains(t.name) ||
          (above != null && faulty.contains(above))) {
        faulty.add(t);
      }
    }
    return faulty;
  }();

  void _checkMembers(
    _RawType t,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
  ) {
    final parameterNames = t.parameters.toSet();
    for (final m in t.members) {
      final namePath = pointer(m.path, 'name');
      if (!_wireName.hasMatch(m.name) ||
          _reservedMemberNames.contains(m.name) ||
          dartReservedMemberNames.contains(m.name) ||
          upperFirst(m.name) == t.name ||
          parameterNames.contains(upperFirst(m.name))) {
        _memberFaults.add(t.name);
      }
      if (!_wireName.hasMatch(m.name)) {
        _add(
          'invalid-member-name',
          namePath,
          'a wire name matches ^[a-z][A-Za-z0-9]*\$',
        );
      } else if (_reservedMemberNames.contains(m.name)) {
        _add(
          'reserved-member-name',
          namePath,
          '${m.name} is a member every object has',
        );
      } else if (dartReservedMemberNames.contains(m.name)) {
        _add(
          'reserved-word',
          namePath,
          '${m.name} is a reserved word or core type name of Dart, which has no escape; the generator never renames a member',
        );
      } else if (upperFirst(m.name) == t.name) {
        _add(
          'member-named-as-its-type',
          namePath,
          '${m.name} has the name of its type ${t.name}',
        );
      } else if (parameterNames.contains(upperFirst(m.name))) {
        _add(
          'member-named-as-type-parameter',
          namePath,
          '${m.name} has the name of a type parameter of ${t.name} in another first-letter case',
        );
      }
      final order = m.order;
      if (order != null && order.isNegative) {
        _memberFaults.add(t.name);
        _add(
          'negative-order',
          pointer(m.path, 'order'),
          'an order is at least 0',
        );
      }
    }
    // Two members of one level with the same order.
    final orders = <BigInt>{};
    for (final m in t.members) {
      final order = m.order;
      if (order != null && !order.isNegative && !orders.add(order)) {
        _memberFaults.add(t.name);
        _add(
          'duplicate-order',
          pointer(m.path, 'order'),
          'two members of ${t.name} have the order $order',
        );
      }
    }
    final facts = _chains[t];
    if (facts == null) {
      _memberFaults.add(t.name);
      return;
    }
    // A wire name occurs once in the chain.
    for (final m in facts.duplicates) {
      _memberFaults.add(t.name);
      _add(
        'duplicate-member-name',
        pointer(m.path, 'name'),
        'the wire name ${m.name} occurs twice in the chain of ${t.name}',
      );
    }
  }

  /// The position of every member is the rank of its sort key among the members of the whole chain (OT-CAT-020). A
  /// type whose chain has another fault in its members has no rank worth comparing.
  void _checkPositions(_RawType t) {
    final facts = _chains[t];
    if (facts == null || _faultyChainTypes().contains(t)) {
      return;
    }
    // The ranks of the levels above come first; within a level the members with an order, then those without by name.
    final ordered = [
      for (final m in t.members)
        if (m.order != null && !m.order!.isNegative) m,
    ]..sort((a, b) => a.order!.compareTo(b.order!));
    final unordered = [
      for (final m in t.members)
        if (m.order == null) m,
    ]..sort((a, b) => a.name.compareTo(b.name));
    final rankOf = <_RawMember, int>{
      for (final (i, m) in [...ordered, ...unordered].indexed)
        m: facts.offset + i,
    };
    for (final m in t.members) {
      final rank = rankOf[m];
      if (rank != null && rank != m.position) {
        _add(
          'invalid-position',
          pointer(m.path, 'position'),
          'the position of ${m.name} is its rank $rank',
        );
      }
    }
  }

  void _checkEnum(_RawType t) {
    final names = <String>{};
    final folded = <String>{};
    final values = <BigInt>{};
    final range = _enumRange(t.underlying);
    for (final v in t.values) {
      final namePath = pointer(v.path, 'name');
      if (!_enumMemberName.hasMatch(v.name)) {
        _add(
          'invalid-name',
          namePath,
          'an enum member name matches ^[A-Za-z][A-Za-z0-9]*\$',
        );
      } else if (!names.add(v.name)) {
        _add(
          'duplicate-enum-name',
          namePath,
          'the enum member ${v.name} is declared twice',
        );
      } else if (!folded.add(v.name.toLowerCase())) {
        _add(
          'name-case-collision',
          namePath,
          '${v.name} differs from another member only in case',
        );
      } else if (_reservedEnumMemberNames.contains(lowerFirst(v.name))) {
        _add(
          'reserved-member-name',
          namePath,
          '${v.name} is a member a Dart enum defines itself',
        );
      } else if (t.isFlags &&
          _reservedFlagsMemberNames.contains(lowerFirst(v.name))) {
        _add(
          'reserved-member-name',
          namePath,
          '${v.name} is a member a generated flags type defines itself',
        );
      } else if (dartReservedMemberNames.contains(lowerFirst(v.name))) {
        _add(
          'reserved-word',
          namePath,
          '${v.name} is, with its first letter lowered, a reserved word or core type name of Dart, which has no escape',
        );
      }
      final valuePath = pointer(v.path, 'value');
      if (!values.add(v.value)) {
        _add(
          'duplicate-enum-value',
          valuePath,
          'the value ${v.value} is declared twice',
        );
      }
      if (range != null && (v.value < range.$1 || v.value > range.$2)) {
        _add(
          'enum-value-range',
          valuePath,
          '${v.value} is outside the range of ${t.underlying}',
        );
      } else if (t.isFlags && v.value.isNegative) {
        _add('flags-negative-value', valuePath, 'a flags value is at least 0');
      }
    }
    if (t.isFlags) {
      // A generated flags type has `none` (no bit) and `all` (every declared bit); a catalog that declares members of
      // those names may only declare those meanings, or `Rights.none` would not be empty and `Rights.all` not everything.
      final mask = t.values.fold(BigInt.zero, (sum, v) => sum | v.value);
      for (final v in t.values) {
        final name = lowerFirst(v.name);
        if (name == 'none' && v.value != BigInt.zero) {
          _add(
            'flags-member-named-none-nonzero',
            pointer(v.path, 'value'),
            'the flags member ${v.name} must be 0: the generated type calls the empty set `none`',
          );
        } else if (name == 'all' && v.value != mask) {
          _add(
            'flags-member-named-all-partial',
            pointer(v.path, 'value'),
            'the flags member ${v.name} must be every declared bit ($mask): the generated type calls that set `all`',
          );
        }
      }
    }
  }

  (BigInt, BigInt)? _enumRange(String kind) {
    final bits = int.tryParse(kind.replaceAll(RegExp(r'[a-z]'), ''));
    if (bits == null) {
      return null;
    }
    final one = BigInt.one;
    return kind.startsWith('u')
        ? (BigInt.zero, (one << bits) - one)
        : (-(one << (bits - 1)), (one << (bits - 1)) - one);
  }

  /// For each case type, the first union (the one declared first) that lists it: it is the one `case-of-two-unions`
  /// names when a later union lists it too.
  Map<String, _RawType> _firstUnionOfCaseType() => _firstUnionOfCase ??= () {
    final first = <String, _RawType>{};
    for (final u in _byName.values.where((u) => u.isUnion)) {
      for (final c in u.cases) {
        first.putIfAbsent(c.type, () => u);
      }
    }
    return first;
  }();

  void _checkUnion(_RawType t) {
    final ids = <String>{};
    final types = <String>{};
    var duplicateIds = false;
    for (final c in t.cases) {
      if (!_wireName.hasMatch(c.id)) {
        _add(
          'invalid-case-id',
          pointer(c.path, 'id'),
          'a case id matches ^[a-z][A-Za-z0-9]*\$',
        );
      } else if (!ids.add(c.id)) {
        duplicateIds = true;
        _add(
          'duplicate-case-id',
          pointer(c.path, 'id'),
          'the case id ${c.id} is declared twice',
        );
      }
      final typePath = pointer(c.path, 'type');
      if (_wireName.hasMatch(c.id) && c.id != lowerFirst(c.type)) {
        _add(
          'case-id-not-type-name',
          pointer(c.path, 'id'),
          'the case id ${c.id} is not its case type ${c.type} with the first letter lowered',
        );
      }
      if (!types.add(c.type)) {
        _add(
          'duplicate-case-type',
          typePath,
          'the case type ${c.type} is declared twice',
        );
      }
      final target = _byName[c.type];
      if (target == null) {
        _add('unknown-type', typePath, 'there is no type ${c.type}');
      } else if (!target.isObject ||
          target.isAbstract ||
          target.parameters.isNotEmpty) {
        _add(
          'case-not-object',
          typePath,
          '${c.type} is not a concrete, non-generic object type',
        );
      } else {
        final facts = _chains[target];
        if (facts != null && facts.root.name != t.name) {
          _add(
            'union-case-not-derived',
            typePath,
            '${c.type} does not have ${t.name} in its parent chain',
          );
        }
        final first = _firstUnionOfCaseType()[c.type];
        if (first != null && first != t) {
          _add(
            'case-of-two-unions',
            typePath,
            '${c.type} is a case of ${first.name} too',
          );
        }
      }
    }
    if (!duplicateIds && t.cases.every((c) => _wireName.hasMatch(c.id))) {
      final rankOf = {
        for (final (i, id) in (ids.toList()..sort()).indexed) id: i,
      };
      for (final c in t.cases) {
        final rank = rankOf[c.id];
        if (rank != null && rank != c.tag) {
          _add(
            'union-tag',
            pointer(c.path, 'tag'),
            'the tag of ${c.id} is its rank $rank',
          );
        }
      }
    }
    for (var i = 1; i < t.cases.length; i++) {
      if (t.cases[i].tag <= t.cases[i - 1].tag) {
        _add(
          'case-order',
          pointer(t.path, 'cases'),
          'the cases are listed in ascending tag order',
        );
        break;
      }
    }
  }

  void _checkSubtypesAreCases(List<_RawType> types) {
    for (final t in types) {
      if (_byName[t.name] != t ||
          !t.isObject ||
          t.isAbstract ||
          t.parentText == null) {
        continue;
      }
      final facts = _chains[t];
      if (facts == null) {
        continue;
      }
      // A union ends a chain, so it can only be the top of it.
      final top = facts.root;
      final caseTypes = top.isUnion
          ? _caseTypeSets.putIfAbsent(
              top,
              () => {for (final c in top.cases) c.type},
            )
          : null;
      if (caseTypes != null && !caseTypes.contains(t.name)) {
        _add(
          'union-subtype-not-case',
          pointer(t.path, 'parent'),
          '${t.name} has ${top.name} in its parent chain and is not one of its cases',
        );
      }
    }
  }

  // ---- generics ----

  /// Closes every template use of the catalog (OT-CAT-022): checks regular recursion, the limits and the member types
  /// after substitution, and returns every closed use ascending by text.
  List<DeclRef> _closeGenerics(
    List<_RawType> types,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
    List<(TypeRef, String)> extraRoots,
  ) {
    void uses(TypeRef t, void Function(DeclRef) add) {
      switch (t) {
        case ListRef():
          uses(t.item, add);
        case MapRef():
          uses(t.value, add);
        case NullableRef():
          uses(t.item, add);
        case DeclRef():
          if (t.args.isNotEmpty) {
            add(t);
            for (final a in t.args) {
              uses(a, add);
            }
          }
        case KindRef() || ParamRef():
          break;
      }
    }

    // Templates that use templates, for the regularity check.
    final templates = {
      for (final t in types)
        if (t.isObject && t.parameters.isNotEmpty) t.name: t,
    };
    final edges = <String, Set<String>>{
      for (final t in templates.values) t.name: <String>{},
    };
    final bodyUses = <String, List<(DeclRef, String)>>{};
    for (final t in templates.values) {
      final list = bodyUses[t.name] = [];
      final parent = parents[t.name];
      if (parent != null) {
        uses(parent, (u) => list.add((u, pointer(t.path, 'parent'))));
      }
      for (final m in t.members) {
        final type = memberTypes[t.name]![m];
        if (type != null) {
          uses(type, (u) => list.add((u, pointer(m.path, 'type'))));
        }
      }
      for (final (use, _) in list) {
        edges[t.name]!.add(use.name);
      }
    }
    // A use that `t` names leads back to `t` exactly when both are in one strongly connected component (the edge
    // from `t` to the use exists).
    final component = _stronglyConnected(edges);

    var regular = true;
    for (final t in templates.values) {
      for (final (use, path) in bodyUses[t.name]!) {
        if (templates.containsKey(use.name) &&
            component[use.name] == component[t.name]) {
          final own = [for (final p in t.parameters) ParamRef(p)];
          final bare =
              use.args.length == own.length &&
              [for (var i = 0; i < own.length; i++) use.args[i] == own[i]]
                  .every((same) => same);
          if (!bare) {
            regular = false;
            _add(
              'non-regular-generic',
              path,
              '${t.name} names ${use.name} with arguments other than its own parameters',
            );
          }
        }
      }
    }
    if (!regular) {
      return const [];
    }

    final closed = <String, DeclRef>{};
    void root(TypeRef type, String path) => uses(
      type,
      (u) => _close(u, path, templates, parents, memberTypes, closed, uses),
    );
    for (final t in types) {
      if (_byName[t.name] != t || t.isEnum) {
        continue;
      }
      if (t.isObject && t.parameters.isNotEmpty) {
        // OT-CAT-022: the body of a template is closed with its own parameters bare, so a template whose closure
        // overflows is refused though no use of it exists. Each use is closed on its own and only the first overflow
        // of the catalog is reported; the closed uses are not kept.
        final body = [
          for (final m in t.members)
            if (memberTypes[t.name]![m] case final type?)
              (type, pointer(m.path, 'type')),
          if (parents[t.name] case final parent?)
            (parent, pointer(t.path, 'parent')),
        ];
        for (final (type, path) in body) {
          uses(type, (u) {
            if (!_limitReported) {
              _close(u, path, templates, parents, memberTypes, {}, uses);
            }
          });
        }
        continue;
      }
      final parent = parents[t.name];
      if (parent != null) {
        root(parent, pointer(t.path, 'parent'));
      }
      for (final m in t.members) {
        final type = memberTypes[t.name]![m];
        if (type != null) {
          root(type, pointer(m.path, 'type'));
        }
      }
    }
    for (final (type, path) in extraRoots) {
      root(type, path);
    }
    _closeEntries(templates, parents, memberTypes, closed, uses);
    if (!_limitReported) {
      _checkFiniteValues(types, parents, memberTypes);
    }
    return [for (final key in closed.keys.toList()..sort()) closed[key]!];
  }

  /// The strongly connected component of every node of [edges] (Tarjan, without recursion): two nodes have the same
  /// number exactly when each reaches the other. A name that is no node has none.
  static Map<String, int> _stronglyConnected(Map<String, Set<String>> edges) {
    final index = <String, int>{};
    final low = <String, int>{};
    final onStack = <String>{};
    final stack = <String>[];
    final component = <String, int>{};
    var counter = 0;
    var components = 0;
    for (final start in edges.keys) {
      if (index.containsKey(start)) {
        continue;
      }
      final work = <(String, Iterator<String>)>[];
      void enter(String node) {
        index[node] = low[node] = counter++;
        stack.add(node);
        onStack.add(node);
        work.add((node, edges[node]!.iterator));
      }

      enter(start);
      while (work.isNotEmpty) {
        final (node, successors) = work.last;
        if (successors.moveNext()) {
          final next = successors.current;
          if (!edges.containsKey(next)) {
            continue;
          }
          if (!index.containsKey(next)) {
            enter(next);
          } else if (onStack.contains(next)) {
            low[node] = min(low[node]!, index[next]!);
          }
          continue;
        }
        work.removeLast();
        if (work.isNotEmpty) {
          final parent = work.last.$1;
          low[parent] = min(low[parent]!, low[node]!);
        }
        if (low[node] == index[node]) {
          String member;
          do {
            member = stack.removeLast();
            onStack.remove(member);
            component[member] = components;
          } while (member != node);
          components++;
        }
      }
    }
    return component;
  }

  /// OT-CAT-023: every declared type has a finite value. A node is a declared type (a template with its own parameters
  /// bare), a closed use of a template, or a union taken as a parent (`@Name`: its own members only). A node has a value
  /// when everything its required members name has one; a list, a map and a nullable slot can be empty and need nothing,
  /// an enum has a value, and a union needs one of its cases. The nodes are the closed uses that required members reach,
  /// each visited once. Every member the pass substitutes is measured and charged to a budget of its own first (the work
  /// and the characters of the closing's budgets), so the pass is bounded by the declared types and that budget whatever
  /// the closing stopped at.
  void _checkFiniteValues(
    List<_RawType> types,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
  ) {
    String keyOf(DeclRef use, bool base) => base ? '@$use' : '$use';
    final needs = <String, List<String>>{};
    final unions = <String>{};
    // The pass has the work and the characters of the closing for itself, as the reference's pass has its own cap: after
    // a refusal for depth alone the closing has stopped, and the closed uses that required members reach can be as many
    // as 4 members per level over any number of levels. A member is charged when it is measured, before it is built.
    var passWork = 0;
    var passChars = 0;
    final queue = <(DeclRef, bool, String)>[
      for (final t in types)
        if (_byName[t.name] == t && !t.isEnum)
          (
            DeclRef(t.name, [for (final p in t.parameters) ParamRef(p)]),
            false,
            t.path,
          ),
    ];
    for (var next = 0; next < queue.length; next++) {
      final (use, base, path) = queue[next];
      final key = keyOf(use, base);
      if (needs.containsKey(key)) {
        continue;
      }
      final list = needs[key] = [];
      final decl = _byName[use.name];
      if (decl == null || decl.isEnum) {
        continue;
      }
      final bound = {
        for (var i = 0; i < decl.parameters.length && i < use.args.length; i++)
          decl.parameters[i]: use.args[i],
      };
      final argumentSizes = {
        for (final entry in bound.entries)
          entry.key: _measure(entry.value, const {}),
      };
      // A need is substituted only when its size is one a visit of the closing accepts, so no expression that the
      // closing did not look at is built here: the closing refuses a member that is over it, and a catalog that has been
      // refused for its depth alone has such members and is not closed further.
      void need(TypeRef type, {bool asBase = false}) {
        final substituted = type.substitute(bound);
        if (substituted is DeclRef && _byName.containsKey(substituted.name)) {
          list.add(keyOf(substituted, asBase));
          queue.add((substituted, asBase, path));
        }
      }

      bool tooBig(TypeRef type) {
        final size = _measure(type, argumentSizes);
        passWork++;
        passChars += size.chars;
        if (!_overVisit(size) &&
            passWork <= _maxCloseWork &&
            passChars <= _maxCloseChars) {
          return false;
        }
        _limitReported = true;
        _add(
          'generic-instantiation-limit',
          path,
          "the finite-value check stops at '${use.name}': the member types it closes are too many or too large to check (OT-CAT-022)",
        );
        return true;
      }

      if (decl.isUnion && !base) {
        unions.add(key);
        for (final c in decl.cases) {
          if (_byName.containsKey(c.type)) {
            need(DeclRef(c.type));
          } else {
            // A case that is not declared is a need that nothing visits, which is met.
            list.add(c.type);
          }
        }
        continue;
      }
      if (decl.isObject && decl.parameters.length != use.args.length) {
        continue;
      }
      for (final m in decl.members) {
        if (memberTypes[decl.name]?[m] case final type?) {
          if (tooBig(type)) {
            return;
          }
          need(type);
        }
      }
      final parent = decl.isObject ? parents[decl.name] : null;
      if (parent != null) {
        if (tooBig(parent)) {
          return;
        }
        final named = parent.substitute(bound);
        need(
          parent,
          asBase: named is DeclRef && (_byName[named.name]?.isUnion ?? false),
        );
      }
    }

    bool met(String need) => !needs.containsKey(need);
    final pending = <String, int>{};
    final dependents = <String, List<String>>{};
    final inhabited = <String>{};
    final ready = <String>[];
    for (final MapEntry(:key, value: list) in needs.entries) {
      final open = [
        for (final need in list)
          if (!met(need)) need,
      ];
      for (final need in open) {
        dependents.putIfAbsent(need, () => []).add(key);
      }
      final count = unions.contains(key)
          ? (open.length < list.length || list.isEmpty ? 0 : 1)
          : open.length;
      pending[key] = count;
      if (count == 0) {
        inhabited.add(key);
        ready.add(key);
      }
    }
    for (var next = 0; next < ready.length; next++) {
      for (final dependent in dependents[ready[next]] ?? const <String>[]) {
        final left = pending[dependent]! - 1;
        pending[dependent] = left;
        if (left == 0 && inhabited.add(dependent)) {
          ready.add(dependent);
        }
      }
    }

    // A type whose parent chain has a cycle, or reaches one, is judged by `parent-cycle` and not here (the reference
    // skips it). Each name is settled once, so the walks of all the types together are linear.
    final cyclic = <String, bool>{};
    bool chainHasCycle(String start) {
      final path = <String>[];
      final onPath = <String>{};
      var result = false;
      for (String? name = start; name != null; name = parents[name]?.name) {
        final known = cyclic[name];
        if (known != null) {
          result = known;
          break;
        }
        if (!onPath.add(name)) {
          result = true;
          break;
        }
        path.add(name);
      }
      for (final name in path) {
        cyclic[name] = result;
      }
      return result;
    }

    for (final t in types) {
      if (_byName[t.name] != t || t.isEnum || chainHasCycle(t.name)) {
        continue;
      }
      final key = t.isObject
          ? '${DeclRef(t.name, [for (final p in t.parameters) ParamRef(p)])}'
          : t.name;
      if (needs.containsKey(key) && !inhabited.contains(key)) {
        _add(
          'uninhabitable-type',
          t.path,
          t.isObject
              ? "'${t.name}' has no finite value: its required members lead back to itself"
              : "'${t.name}' has no finite value: none of its cases has one",
        );
      }
    }
  }

  /// The separators (`<`, `>` and `,`) and the characters in the text of [type] with each parameter of [arguments]
  /// replaced by an argument of that size, counted on the structure: the text is not built, so the count costs the size of
  /// [type] and no more, whatever the arguments name.
  _Size _measure(TypeRef type, Map<String, _Size> arguments) => switch (type) {
    KindRef(:final kind) => _Size(0, kind.length),
    ParamRef(:final name) => arguments[name] ?? _Size(0, name.length),
    ListRef(:final item) => _measure(item, arguments) + const _Size(2, 6),
    NullableRef(:final item) => _measure(item, arguments) + const _Size(2, 10),
    MapRef(:final value, :final uuidKey) =>
      _measure(value, arguments) +
          (uuidKey ? const _Size(3, 10) : const _Size(2, 5)),
    DeclRef(:final name, :final args) =>
      args.isEmpty
          ? _Size(0, name.length)
          : args.fold(
              _Size(args.length + 1, name.length + args.length + 1),
              (sum, a) => sum + _measure(a, arguments),
            ),
  };

  /// Whether a member type of that [size] after closing is over what one visit may build: more parts than OT-CAT-022
  /// allows a closed use, or more characters than any closed use of a catalog of this size can have.
  bool _overVisit(_Size size) =>
      size.separators > _maxVisitSeparators || size.chars > _maxVisitChars;

  /// The entries of `closedUses` (OT-CAT-004): each a closed use of a template, in order, unique, and not already named
  /// or reached by the rest of the catalog, including the types operations name.
  void _closeEntries(
    Map<String, _RawType> templates,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
    Map<String, DeclRef> closed,
    void Function(TypeRef, void Function(DeclRef)) uses,
  ) {
    final base = closed.keys.toSet();
    final entries = <int, DeclRef>{};
    final reached = <int, Map<String, DeclRef>>{};
    for (var i = 0; i < _closedUses.length; i++) {
      final text = _closedUses[i];
      if (text == null) {
        continue;
      }
      final path = pointer('/closedUses', i);
      final use = _resolve(text, path, const {});
      if (use == null) {
        continue;
      }
      if (use is! DeclRef || use.args.isEmpty) {
        _add(
          'invalid-closed-use',
          path,
          'an entry of closedUses is a closed use of a template, and $text is not',
        );
        continue;
      }
      entries[i] = use;
      final own = <String, DeclRef>{};
      _close(use, path, templates, parents, memberTypes, own, uses);
      reached[i] = own;
      closed.addAll(own);
    }
    final texts = [for (final t in _closedUses) ?t];
    if (texts.toSet().length != texts.length) {
      _add(
        'duplicate-closed-use',
        '/closedUses',
        'an entry of closedUses is written twice',
      );
    }
    for (var i = 1; i < _closedUses.length; i++) {
      final a = _closedUses[i - 1];
      final b = _closedUses[i];
      if (a != null && b != null && _compareBytes(a, b) > 0) {
        _add(
          'closed-use-order',
          '/closedUses',
          'closedUses is ascending by the UTF-8 bytes of its entries',
        );
        break;
      }
    }
    if (texts.toSet().length != texts.length) {
      return;
    }
    final entryTexts = {
      for (final entry in entries.entries) entry.key: entry.value.toString(),
    };
    for (final i in entries.keys) {
      final key = entryTexts[i]!;
      var redundant = base.contains(key);
      for (final j in entries.keys) {
        if (redundant || j == i) {
          continue;
        }
        final reachesIt = reached[j]!.containsKey(key) && entryTexts[j] != key;
        final reachesBack = reached[i]!.containsKey(entryTexts[j]);
        // Of two entries that reach each other, the later one is redundant.
        if (reachesIt && (!reachesBack || j < i)) {
          redundant = true;
        }
      }
      if (redundant) {
        _add(
          'redundant-closed-use',
          pointer('/closedUses', i),
          '$key is already named or reached by the rest of the catalog',
        );
      }
    }
  }

  /// Compares two ASCII texts by their UTF-8 bytes.
  int _compareBytes(String a, String b) => a.compareTo(b);

  void _close(
    DeclRef use,
    String origin,
    Map<String, _RawType> templates,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
    Map<String, DeclRef> closed,
    void Function(TypeRef, void Function(DeclRef)) uses,
  ) {
    final key = use.toString();
    if (closed.containsKey(key)) {
      return;
    }
    if (closed.length >= _maxClosedUses ||
        key.split(RegExp(r'[<>,]')).length > _maxExpressionParts) {
      _limitReported = true;
      _add(
        'generic-instantiation-limit',
        origin,
        'closing the templates needs more than $_maxClosedUses closed uses or an expression of more than $_maxExpressionParts parts',
      );
      return;
    }
    closed[key] = use;
    final template = templates[use.name];
    if (template == null) {
      return;
    }
    final bound = {
      for (var i = 0; i < template.parameters.length; i++)
        template.parameters[i]: use.args[i],
    };
    final argumentSizes = {
      for (final entry in bound.entries)
        entry.key: _measure(entry.value, const {}),
    };
    void visit(TypeRef type) {
      if (_closeWork > _maxCloseWork || _closeChars > _maxCloseChars) {
        return;
      }
      final size = _measure(type, argumentSizes);
      if (_overVisit(size)) {
        // Counted on the structure, so that the expression is never built, printed or walked: one visit costs at most
        // the size of the member type and of the arguments, whatever they name.
        _limitReported = true;
        _add(
          'generic-instantiation-limit',
          origin,
          'a member type of ${template.name} closes to an expression of more than $_maxExpressionParts parts or $_maxVisitChars characters',
        );
        return;
      }
      if (!_spend(origin, size.chars)) {
        return;
      }
      final substituted = type.substitute(bound);
      if (_withinDepth(substituted, origin) == null) {
        return;
      }
      uses(
        substituted,
        (u) => _close(u, origin, templates, parents, memberTypes, closed, uses),
      );
    }

    final parent = parents[template.name];
    if (parent != null) {
      visit(parent);
    }
    for (final m in template.members) {
      final type = memberTypes[template.name]![m];
      if (type != null) {
        visit(type);
      }
    }
  }
}

sealed class _ClientDefaultSlot {
  const _ClientDefaultSlot();
}

final class _BoolSlot extends _ClientDefaultSlot {
  const _BoolSlot();
}

final class _IntSlot extends _ClientDefaultSlot {
  const _IntSlot(this.kind);
  final String kind;
}

final class _StringSlot extends _ClientDefaultSlot {
  const _StringSlot();
}

final class _EnumSlot extends _ClientDefaultSlot {
  const _EnumSlot(this.decl);
  final _RawType decl;
}

/// OT-CAT-111 request and read sets. A union reached as a parent does not pull its cases; a union
/// reached as a value does.
final class _ReachWalk {
  _ReachWalk(this._byName, this._parents, this._memberTypes);

  final Map<String, _RawType> _byName;
  final Map<String, DeclRef?> _parents;
  final Map<String, Map<_RawMember, TypeRef?>> _memberTypes;
  final Set<String> _expanded = {};
  int _steps = 0;

  final Set<String> requestNames = {};
  final Set<String> readNames = {};
  bool limited = false;

  void consider(OperationDecl operation) {
    final request = operation.shape != 'push';
    walk(operation.response, asValue: true, request: false, depth: 0);
    final body = operation.request;
    if (body != null) {
      walk(body, asValue: true, request: request, depth: 0);
    }
    for (final parameter in operation.parameters) {
      walk(parameter.type, asValue: true, request: request, depth: 0);
    }
  }

  void rootName(String name, {required bool request}) {
    walk(DeclRef(name), asValue: true, request: request, depth: 0);
  }

  void walk(
    TypeRef expression, {
    required bool asValue,
    required bool request,
    required int depth,
  }) {
    if (limited) {
      return;
    }
    if (depth > _maxNesting ||
        expression.toString().length > _maxExpressionLength) {
      limited = true;
      return;
    }
    _steps++;
    if (_steps > 8192) {
      limited = true;
      return;
    }
    switch (expression) {
      case ListRef(:final item):
        walk(item, asValue: true, request: request, depth: depth + 1);
      case MapRef(:final value):
        walk(value, asValue: true, request: request, depth: depth + 1);
      case NullableRef(:final item):
        walk(item, asValue: true, request: request, depth: depth + 1);
      case KindRef() || ParamRef():
        return;
      case DeclRef(:final name, :final args):
        _walkNamed(
          name,
          args,
          asValue: asValue,
          request: request,
          depth: depth,
        );
    }
  }

  void _walkNamed(
    String name,
    List<TypeRef> args, {
    required bool asValue,
    required bool request,
    required int depth,
  }) {
    final decl = _byName[name];
    if (decl == null || decl.isEnum) {
      return;
    }
    if (decl.isUnion) {
      if (args.isEmpty) {
        _walkUnion(decl, asValue: asValue, request: request, depth: depth);
      }
      return;
    }
    _walkObject(decl, DeclRef(name, args), request: request, depth: depth);
  }

  void _walkObject(
    _RawType obj,
    DeclRef named, {
    required bool request,
    required int depth,
  }) {
    if (!_expanded.add('${_side(request)}obj:$named') || limited) {
      return;
    }
    _names(request).add(obj.name);
    if (obj.parameters.length != named.args.length) {
      return;
    }
    final bound = {
      for (var i = 0; i < obj.parameters.length; i++)
        obj.parameters[i]: named.args[i],
    };
    final members = _memberTypes[obj.name];
    if (members != null) {
      for (final member in obj.members) {
        final type = members[member];
        if (type != null) {
          walk(
            type.substitute(bound),
            asValue: true,
            request: request,
            depth: depth + 1,
          );
          if (limited) {
            return;
          }
        }
      }
    }
    final parent = _parents[obj.name];
    if (parent != null) {
      walk(
        parent.substitute(bound),
        asValue: false,
        request: request,
        depth: depth + 1,
      );
    }
  }

  void _walkUnion(
    _RawType union, {
    required bool asValue,
    required bool request,
    required int depth,
  }) {
    final side = _side(request);
    if (asValue) {
      if (!_expanded.add('${side}uval:${union.name}')) {
        return;
      }
      _names(request).add(union.name);
      _walkUnionMembers(union, request: request, depth: depth);
      for (final c in union.cases) {
        walk(
          DeclRef(c.type),
          asValue: true,
          request: request,
          depth: depth + 1,
        );
        if (limited) {
          return;
        }
      }
      return;
    }
    if (!_expanded.add('${side}upar:${union.name}')) {
      return;
    }
    _names(request).add(union.name);
    _walkUnionMembers(union, request: request, depth: depth);
  }

  void _walkUnionMembers(
    _RawType union, {
    required bool request,
    required int depth,
  }) {
    if (!_expanded.add('${_side(request)}umem:${union.name}')) {
      return;
    }
    final members = _memberTypes[union.name];
    if (members == null) {
      return;
    }
    for (final member in union.members) {
      final type = members[member];
      if (type != null) {
        walk(type, asValue: true, request: request, depth: depth + 1);
        if (limited) {
          return;
        }
      }
    }
  }

  Set<String> _names(bool request) => request ? requestNames : readNames;

  static String _side(bool request) => request ? 'req:' : 'read:';
}

/// The separators and characters of the text of a type expression (see `_Reader._measure`).
final class _Size {
  const _Size(this.separators, this.chars);

  final int separators;
  final int chars;

  _Size operator +(_Size other) =>
      _Size(separators + other.separators, chars + other.chars);
}
