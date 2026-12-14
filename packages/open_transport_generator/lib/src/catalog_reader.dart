import 'dart:collection' show Queue;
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

final RegExp _nameCharacter = RegExp(r'[A-Za-z0-9]');
final RegExp _nameStart = RegExp(r'^[A-Za-z]');

/// Whether the canonical decimal text [a] is greater than the canonical decimal text [b]: a longer text is greater, and texts of one
/// length compare by their digits.
bool _canonicalAbove(String a, String b) =>
    a.length != b.length ? a.length > b.length : a.compareTo(b) > 0;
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

/// The limits of OT-CAT-022 (they are the only budget of a catalog): the distinct closed uses of all of it, the parts of a
/// closed use and of each closed member, and the parts of all the closed members together.
const int _maxClosedUses = 16384;
const int _maxNodes = 1024;
const int _maxParts = 1048576;

/// The most collections and generic uses one type expression nests: the depth limit of the wire (OT-WIRE-600).
const int _maxNesting = 64;

/// The most syntactic levels a type expression may have: a constructor (`nullable<`, `list<`, `map<`, a closed generic `Name<`)
/// or the kind or bare name at the end of one path of the text, counted along the deepest path. The most that a valid expression
/// has is 130: the 64 levels of OT-CAT-053 with a `nullable` around each and around the innermost kind (OT-CAT-022).
const int _maxSyntacticLevels = 130;

/// The most ancestors of a type (OT-CAT-021).
const int _maxAncestors = 64;

/// The most code points of the `pattern` of a service, a hub or an operation (OT-CAT-071).
const int _maxPatternCodePoints = 8192;

/// The most characters of a type expression (OT-CAT-052).
const int _maxExpressionLength = 4096;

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

  /// The distinct closed uses passed the first limit, or the parts the third: no closing goes on (OT-CAT-022).
  bool _countLimitReached = false;

  /// The parts of the closed members of every closed use so far (the third limit of OT-CAT-022).
  int _closedParts = 0;

  /// The templates refused as non-regular: they are not closed, and the finite-value pass takes them to have a value.
  final Set<String> _nonRegular = {};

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
    // Every number of a catalog is an integer in canonical text of at most 40 characters (catalog.md section 1): the shape
    // layer judges it wherever it stands, so no rule reads a document that holds another.
    _checkNumbers(document, '');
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
        // The digits are canonical (no leading zero) and of any length: they are compared as text, never parsed.
        if (parts[0] != '$_supportedMajor' ||
            _canonicalAbove(parts[1], '$_supportedMinor')) {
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
    // The shape of the services is judged with the shape of the types, before any rule reads either (OT-CAT-071).
    final beforeServices = _findings.length;
    final rawServices = _readServices(
      services is List<Object?> ? services : null,
    );
    final servicesRead = _findings.length == beforeServices;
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
      rawServices,
      servicesRead: servicesRead,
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

  void _checkNumbers(Object? value, String path) {
    switch (value) {
      case NonIntegerNumber():
        _add(
          'schema',
          path,
          'a number of a catalog is an integer in canonical text of at most $maxIntegerTokenLength characters (no fraction, no exponent, no leading zero)',
        );
      case final Map<String, Object?> map:
        for (final entry in map.entries) {
          _checkNumbers(entry.value, pointer(path, entry.key));
        }
      case final List<Object?> list:
        for (var i = 0; i < list.length; i++) {
          _checkNumbers(list[i], pointer(path, i));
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
      pattern: _patternText(map, path),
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
    final pattern = _patternText(map, path);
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
      if (role is! String) {
        _add(
          'schema',
          pointer(pointer(path, 'roles'), i),
          'a role is a string',
        );
        continue;
      }
      if (!_roleName.hasMatch(role)) {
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
      if (roles.isNotEmpty && _compareUtf8(role, roles.last) < 0) {
        _add(
          'roles-order',
          pointer(path, 'roles'),
          "the roles '${roles.last}' and '$role' are not in ascending order of their UTF-8 bytes: the array is a set and has one form (OT-CAT-122)",
        );
      }
      roles.add(role);
    }
    return SecurityDecl(roles: roles);
  }

  /// Compares [a] and [b] by their UTF-8 bytes (OT-CAT-122).
  static int _compareUtf8(String a, String b) {
    final x = utf8.encode(a);
    final y = utf8.encode(b);
    for (var i = 0; i < x.length && i < y.length; i++) {
      if (x[i] != y[i]) {
        return x[i] - y[i];
      }
    }
    return x.length - y.length;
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
    if (pattern.runes.length > _maxPatternCodePoints) {
      _add(
        'schema',
        pointer(path, 'pattern'),
        'a pattern has at most $_maxPatternCodePoints code points (OT-CAT-071)',
      );
    }
    final shape = _enumString(map, 'shape', path, _operationShapes);
    // `method` exists exactly when `rest` is listed (OT-CAT-060): the rules judge that, so a key that is there is read here
    // and an absent one is no schema finding.
    final method = map.containsKey('method')
        ? _enumString(map, 'method', path, _httpMethods)
        : null;
    final hasMethodKey = map.containsKey('method');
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
    if (name == null ||
        shape == null ||
        (hasMethodKey && method == null) ||
        response == null) {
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
      if (problems.isNotEmpty && status < problems.last) {
        _add(
          'problems-order',
          path,
          'the statuses ${problems.last} and $status are not in ascending order: the array is a set and has one form (OT-CAT-063)',
        );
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

  /// The `pattern` of a service or a hub: a non-empty string of at most 8,192 code points (OT-CAT-071; a surrogate pair is
  /// one).
  String? _patternText(Map<String, Object?> map, String path) {
    final text = _string(map, 'pattern', path, nonEmpty: true);
    if (text != null && text.runes.length > _maxPatternCodePoints) {
      _add(
        'schema',
        pointer(path, 'pattern'),
        'a pattern has at most $_maxPatternCodePoints code points (OT-CAT-071)',
      );
    }
    return text;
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
    List<RawService> rawServices, {
    required bool servicesRead,
  }) {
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
    var uses = const <DeclRef>[];
    var services = const <ServiceDecl>[];
    // CatalogCheck returns after schema and free-text faults and does not run
    // ServiceRules. A clientDefault finding is a later rule: services still run.
    if (servicesRead) {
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
      _checkClientDefaultReach(
        types,
        parents,
        memberTypes,
        services,
        _entryUses,
      );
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
    final walk = _ReachWalk(
      _byName,
      parents,
      memberTypes,
      _intern,
      _closedMembers,
      _isClosedUse,
    );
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
      walk.walk(use, asValue: true, request: false);
    }
    if (walk.limited) {
      // A walk that reached a closed use that closing refused, or did not close, takes every clientDefault to be reachable
      // from a read, and reports nothing of its own: the one `generic-instantiation-limit` of the catalog is that of closing
      // (OT-CAT-022).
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

  /// Whether the last [_parseExpression] stopped because the text nests more than [_maxSyntacticLevels] levels.
  bool _parseTooDeep = false;

  /// Parses a type expression. A text that nests more than [_maxSyntacticLevels] syntactic levels is refused before it is built
  /// (OT-CAT-022): the parser is recursive, so a text of 100,000 `list<` opened must not use the stack.
  _RawExpr? _parseExpression(String text) {
    var index = 0;
    _parseTooDeep = false;
    _RawExpr? parse(int level) {
      if (level > _maxSyntacticLevels) {
        _parseTooDeep = true;
        return null;
      }
      final start = index;
      while (index < text.length && _nameCharacter.hasMatch(text[index])) {
        index++;
      }
      final name = text.substring(start, index);
      if (name.isEmpty || !_nameStart.hasMatch(name)) {
        return null;
      }
      final args = <_RawExpr>[];
      if (index < text.length && text[index] == '<') {
        index++;
        while (true) {
          final arg = parse(level + 1);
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

    final result = parse(1);
    return result == null || index != text.length ? null : result;
  }

  /// Resolves the type expression [text] at [path]. [params] are the type parameters in scope. Findings are added at
  /// [path]; null means a finding was added.
  TypeRef? _resolve(String text, String path, Set<String> params) {
    final raw = _parseExpression(text);
    if (raw == null) {
      if (_parseTooDeep) {
        _add(
          'type-nesting-too-deep',
          path,
          'the type expression nests more than $_maxSyntacticLevels syntactic levels (OT-CAT-022)',
        );
        return null;
      }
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
      if (_parseTooDeep) {
        _add(
          'type-nesting-too-deep',
          path,
          'the type expression nests more than $_maxSyntacticLevels syntactic levels (OT-CAT-022)',
        );
        return null;
      }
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
    final ancestors = <_RawType, int>{};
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
      // OT-CAT-021: a type has at most 64 ancestors; the first type over the limit of its chain is the one refused, at its
      // `parent`, so a chain is reported once.
      final depth = above == null ? 0 : ancestors[above]! + 1;
      ancestors[t] = depth;
      if (depth == _maxAncestors + 1) {
        _add(
          'parent-chain-too-deep',
          pointer(t.path, 'parent'),
          '${t.name} has more than $_maxAncestors ancestors (OT-CAT-021)',
        );
      }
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

    _nonRegular.clear();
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
            _nonRegular.add(t.name);
            _add(
              'non-regular-generic',
              path,
              '${t.name} names ${use.name} with arguments other than its own parameters',
            );
          }
        }
      }
    }
    final closed = <int, DeclRef>{};
    void root(TypeRef type, String path) => uses(type, (u) {
      _rootUses.add(_intern(u));
      _close(u, path, templates, parents, memberTypes, closed, uses);
    });
    for (final t in types) {
      if (_byName[t.name] != t || t.isEnum) {
        continue;
      }
      if (t.isObject && t.parameters.isNotEmpty) {
        // A template is judged as it is declared: a use in its body that names a type parameter is no closed use, and it
        // is closed when a closed use of the template is (OT-CAT-022).
        continue;
      }
      for (final m in t.members) {
        final type = memberTypes[t.name]![m];
        if (type != null) {
          root(type, pointer(m.path, 'type'));
        }
      }
      final parent = parents[t.name];
      if (parent != null) {
        root(parent, pointer(t.path, 'parent'));
      }
    }
    for (final (type, path) in extraRoots) {
      root(type, path);
    }
    _closeEntries(templates, parents, memberTypes, closed, uses);
    _checkFiniteValues(types, parents, memberTypes);
    // The order of the result is by structure, so the text of a closed use is never made (OT-CAT-022).
    return closed.values.toList()..sort(_compareClosedUses);
  }

  /// The order of two closed uses: by structure, never by text. Two types are compared by their kind of expression (a kind, a
  /// parameter, a list, a nullable, a map, a named type) and then by their parts: a name by its characters, then its arguments in
  /// turn, a shorter list of arguments first. Structures that are equal are equal by their number, so a part that both have is
  /// never walked.
  int _compareClosedUses(DeclRef a, DeclRef b) => _compareTypes(a, b);

  int _compareTypes(TypeRef a, TypeRef b) {
    if (identical(a, b) || _intern(a) == _intern(b)) {
      return 0;
    }
    int rank(TypeRef t) => switch (t) {
      KindRef() => 0,
      ParamRef() => 1,
      ListRef() => 2,
      NullableRef() => 3,
      MapRef() => 4,
      DeclRef() => 5,
    };
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) {
      return byRank;
    }
    return switch ((a, b)) {
      (KindRef(:final kind), KindRef(kind: final other)) => kind.compareTo(
        other,
      ),
      (ParamRef(:final name), ParamRef(name: final other)) => name.compareTo(
        other,
      ),
      (ListRef(:final item), ListRef(item: final other)) => _compareTypes(
        item,
        other,
      ),
      (NullableRef(:final item), NullableRef(item: final other)) =>
        _compareTypes(item, other),
      (
        MapRef(:final value, :final uuidKey),
        MapRef(value: final otherValue, uuidKey: final otherKey),
      ) =>
        uuidKey != otherKey
            ? (uuidKey ? 1 : 0).compareTo(otherKey ? 1 : 0)
            : _compareTypes(value, otherValue),
      (
        DeclRef(:final name, :final args),
        DeclRef(name: final otherName, args: final otherArgs),
      ) =>
        name != otherName
            ? name.compareTo(otherName)
            : _compareArguments(args, otherArgs),
      _ => 0,
    };
  }

  int _compareArguments(List<TypeRef> a, List<TypeRef> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      final order = _compareTypes(a[i], b[i]);
      if (order != 0) {
        return order;
      }
    }
    return a.length.compareTo(b.length);
  }

  /// The strongly connected component of every node of [edges] (Tarjan, without recursion): two nodes have the same
  /// number exactly when each reaches the other, and a component has a greater number than every component it reaches. A
  /// name that is no node has none.
  static Map<K, int> _stronglyConnected<K>(Map<K, Iterable<K>> edges) {
    final index = <K, int>{};
    final low = <K, int>{};
    final onStack = <K>{};
    final stack = <K>[];
    final component = <K, int>{};
    var counter = 0;
    var components = 0;
    for (final start in edges.keys) {
      if (index.containsKey(start)) {
        continue;
      }
      final work = <(K, Iterator<K>)>[];
      void enter(K node) {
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
          K member;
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

  /// OT-CAT-023: every type has a finite value. A type has one when everything its required members name has one; a list,
  /// a map and a nullable slot can be empty and need nothing, a union needs one case, and a type parameter stands for a
  /// type that has one. A template is judged once, in its declared form, and a use of it asks for the arguments of the
  /// parameters the template requires, found by one fixed point over the templates, so no use is ever closed: the pass
  /// visits each member and each use written in the catalog a bounded number of times and has no budget of its own (the
  /// budget of OT-CAT-022 is that of closing). A template refused as non-regular is taken to have a value.
  void _checkFiniteValues(
    List<_RawType> types,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
  ) {
    final requirers = <String, _Requirer>{};
    final work = Queue<(_Requirer, TypeRef?, _RequiredUse?, int)>();
    final declared = [
      for (final t in types)
        if (_byName[t.name] == t && !t.isEnum) t,
    ];
    for (final t in declared) {
      if (t.isUnion) {
        requirers['@${t.name}'] = _Requirer({});
        requirers[t.name] = _Requirer({});
      } else {
        requirers[t.name] = _Requirer({
          for (var i = 0; i < t.parameters.length; i++) t.parameters[i]: i,
        });
      }
    }
    void need(_Requirer holder, String name) {
      if (holder.needSet.add(name)) {
        holder.needs.add(name);
      }
    }

    bool isTemplate(String name, int arguments) {
      final t = _byName[name];
      return t != null &&
          t.isObject &&
          t.parameters.isNotEmpty &&
          t.parameters.length == arguments;
    }

    for (final t in declared) {
      if (!t.isObject || _nonRegular.contains(t.name)) {
        continue;
      }
      final holder = requirers[t.name]!;
      final chainValid = _chainValid(t, parents);
      final parent = parents[t.name];
      for (final m in t.members) {
        if (memberTypes[t.name]![m] case final type?) {
          work.add((holder, type, null, 0));
        }
      }
      if (parent != null && chainValid) {
        // A parent that parent-cycle refuses is not followed; a union as a parent is its base members.
        if (parent.args.isEmpty && (_byName[parent.name]?.isUnion ?? false)) {
          need(holder, '@${parent.name}');
        } else {
          work.add((holder, parent, null, 0));
        }
      }
    }
    for (final u in declared.where((t) => t.isUnion)) {
      final anyOf = requirers[u.name]!;
      for (final c in u.cases) {
        need(anyOf, c.type);
      }
      final members = requirers['@${u.name}']!;
      for (final m in u.members) {
        if (memberTypes[u.name]?[m] case final type?) {
          work.add((members, type, null, 0));
        }
      }
    }

    while (work.isNotEmpty) {
      final (holder, expression, use, argument) = work.removeFirst();
      if (use != null) {
        if (use.arguments.add(argument)) {
          work.add((use.holder, use.use.args[argument], null, 0));
        }
        continue;
      }
      switch (expression) {
        case ListRef() || NullableRef() || MapRef():
          // Not required: a list, a map and a nullable slot can be empty or null.
          break;
        case ParamRef(:final name):
          // A type parameter stands for a type that has a value: its use requires the argument of the use.
          final position = holder.parameters[name];
          if (position != null && holder.required.add(position)) {
            for (final user in holder.uses) {
              work.add((holder, null, user, position));
            }
          }
        case DeclRef(:final name, :final args) when args.isEmpty:
          if (requirers.containsKey(name) &&
              (_byName[name]?.parameters.isEmpty ?? false)) {
            need(holder, name);
          }
        case DeclRef(:final name, :final args)
            when requirers.containsKey(name) &&
                isTemplate(name, args.length) &&
                !_nonRegular.contains(name):
          final callee = requirers[name]!;
          final required = _RequiredUse(holder, expression);
          callee.uses.add(required);
          need(holder, name);
          for (final position in callee.required.toList()) {
            work.add((holder, null, required, position));
          }
        default:
          break;
      }
    }

    final inhabited = _inhabited({
      for (final entry in requirers.entries)
        entry.key: (
          entry.value.needs,
          !entry.key.startsWith('@') && (_byName[entry.key]?.isUnion ?? false),
        ),
    });
    for (final t in declared) {
      if (t.isObject && !_chainValid(t, parents)) {
        continue;
      }
      if (inhabited.contains(t.name)) {
        continue;
      }
      _add(
        'uninhabitable-type',
        t.path,
        t.isObject
            ? "'${t.name}' has no finite value: its required members lead back to itself"
            : "'${t.name}' has no finite value: none of its cases has one",
      );
    }
  }

  /// The verdict of [_chainValid] for each name it has walked: every name of a walk has the verdict of the walk, so a chain is
  /// walked once for the catalog.
  final Map<String, bool> _chainVerdicts = {};

  /// Whether the parent chain of [t] has no cycle and every parent is declared (a chain that `parent-cycle` refuses is not
  /// followed).
  bool _chainValid(_RawType t, Map<String, DeclRef?> parents) {
    final path = <String>[];
    final onPath = <String>{};
    var valid = true;
    for (String? name = t.name; name != null; name = parents[name]?.name) {
      final known = _chainVerdicts[name];
      if (known != null) {
        valid = known;
        break;
      }
      if (!onPath.add(name)) {
        valid = false;
        break;
      }
      path.add(name);
      if (_byName[name] == null) {
        break;
      }
    }
    for (final name in path) {
      _chainVerdicts[name] = valid;
    }
    return valid;
  }

  /// The nodes that have a value: a worklist over the reverse edges, linear in nodes and edges. A need that is no node, or
  /// an enum, has one.
  Set<String> _inhabited(Map<String, (List<String>, bool)> nodes) {
    bool trivial(String name) =>
        !nodes.containsKey(name) || (_byName[name]?.isEnum ?? false);
    final pending = <String, int>{};
    final reverse = <String, List<String>>{};
    final inhabited = <String>{};
    final queue = Queue<String>();
    for (final MapEntry(:key, value: (needs, anyOf)) in nodes.entries) {
      pending[key] = anyOf
          ? (needs.isEmpty || needs.any(trivial) ? 0 : 1)
          : needs.where((n) => !trivial(n)).length;
      for (final need in needs.where((n) => !trivial(n))) {
        reverse.putIfAbsent(need, () => []).add(key);
      }
      if (pending[key] == 0 && inhabited.add(key)) {
        queue.add(key);
      }
    }
    while (queue.isNotEmpty) {
      final done = queue.removeFirst();
      for (final dependent in reverse[done] ?? const <String>[]) {
        if (!inhabited.contains(dependent)) {
          final left = pending[dependent]! - 1;
          pending[dependent] = left;
          if (left == 0) {
            inhabited.add(dependent);
            queue.add(dependent);
          }
        }
      }
    }
    return inhabited;
  }

  /// The parts of [type]: each name, kind, `list`, `map` (its key is a part too) and `nullable`; a type parameter counts as
  /// the argument it is bound to in [sizes]. Counted on the structure, so the expression is never built.
  int _parts(TypeRef type, Map<String, int> sizes) => switch (type) {
    KindRef() => 1,
    ParamRef(:final name) => sizes[name] ?? 1,
    ListRef(:final item) => 1 + _parts(item, sizes),
    NullableRef(:final item) => 1 + _parts(item, sizes),
    MapRef(:final value) => 1 + _parts(value, sizes),
    DeclRef(:final args) => args.fold(1, (sum, a) => sum + _parts(a, sizes)),
  };

  /// Whether [use] is a closed use: every type it names is declared and it names no type parameter.
  bool _isClosedUse(DeclRef use) =>
      !_namesParameter(use) && !_namesUndeclared(use);

  bool _namesUndeclared(TypeRef type) => switch (type) {
    ParamRef() || KindRef() => false,
    ListRef(:final item) || NullableRef(:final item) => _namesUndeclared(item),
    MapRef(:final value) => _namesUndeclared(value),
    DeclRef(:final name, :final args) =>
      _byName[name] == null || args.any(_namesUndeclared),
  };

  /// Whether [type] names a type parameter: a use of that kind is no closed use (OT-CAT-022).
  bool _namesParameter(TypeRef type) => switch (type) {
    ParamRef() => true,
    KindRef() => false,
    ListRef(:final item) || NullableRef(:final item) => _namesParameter(item),
    MapRef(:final value) => _namesParameter(value),
    DeclRef(:final args) => args.any(_namesParameter),
  };

  /// The entries of `closedUses` (OT-CAT-004): each a closed use of a template, in order, unique, and not already named
  /// or reached by the rest of the catalog, including the types operations name.
  void _closeEntries(
    Map<String, _RawType> templates,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
    Map<int, DeclRef> closed,
    void Function(TypeRef, void Function(DeclRef)) uses,
  ) {
    // The closed uses that something other than an entry names, or that closing a template one of them names reaches (a template
    // that closing refused reaches nothing): an entry for one of them is redundant.
    final base = _reachedKeys(_rootUses);
    final entries = <int, DeclRef>{};
    final writtenUses = <int, List<DeclRef>>{};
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
      _entryUses.add(use);
      // The entry and the closed uses that its arguments write are closed, and are where its reach begins.
      final written = writtenUses[i] = [];
      uses(use, (u) {
        written.add(u);
        _close(u, path, templates, parents, memberTypes, closed, uses);
      });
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
    final entryKeys = {
      for (final entry in entries.entries) entry.key: _intern(entry.value),
    };
    // What closing each entry reaches: which entries are its closed use or are reached from it through the expansions that
    // closing made once (OT-CAT-022). A use that was closed before is reached again and charged nothing.
    final order = entries.keys.toList();
    final position = {for (var n = 0; n < order.length; n++) order[n]: n};
    final reached = _entriesReachedFrom(
      [for (final i in order) entryKeys[i]!],
      [
        for (final i in order) [for (final u in writtenUses[i]!) _intern(u)],
      ],
    );
    for (final i in entries.keys) {
      final key = entryKeys[i]!;
      var redundant = base.contains(key);
      for (final j in entries.keys) {
        if (redundant || j == i) {
          continue;
        }
        final reachesIt =
            _bit(reached[position[j]!], position[i]!) && entryKeys[j] != key;
        final reachesBack = _bit(reached[position[i]!], position[j]!);
        // Of two entries that reach each other, the later one is redundant.
        if (reachesIt && (!reachesBack || j < i)) {
          redundant = true;
        }
      }
      if (redundant) {
        _add(
          'redundant-closed-use',
          pointer('/closedUses', i),
          '${entries[i]} is already named or reached by the rest of the catalog',
        );
      }
    }
  }

  static bool _bit(BigInt bits, int index) =>
      ((bits >> index) & BigInt.one) == BigInt.one;

  /// For each entry, the entries (by position) that are among the closed uses it writes (`starts`: itself and those its
  /// arguments write) or that closing them reaches, as the bits of a number; `entryKeys` are the numbers of the entries
  /// themselves. The expansions that closing made are one graph over the closed uses; its components are found once (Tarjan,
  /// with no stack of calls) and the entries a component reaches are the entries it holds and those of the components it has an
  /// edge to, so the work is the size of the graph and not that size for each entry (OT-CAT-022: every other work of a check is
  /// bounded by the size of the catalog and the three limits).
  /// The closed uses that closing reaches from [starts]: the keys themselves and, through the expansions, those below them.
  Set<int> _reachedKeys(Iterable<int> starts) {
    final seen = <int>{};
    final stack = [...starts];
    while (stack.isNotEmpty) {
      final key = stack.removeLast();
      if (seen.add(key)) {
        stack.addAll(_expansionKeys(key));
      }
    }
    return seen;
  }

  /// The numbers of the closed uses that closing the closed use [key] once reaches: none when the count limit stopped the
  /// closing or a member of a use of its template was refused (OT-CAT-022).
  List<int> _expansionKeys(int key) =>
      _countLimitReached || _closureRefused.contains(_expansionTemplate[key])
      ? const []
      : [
          for (final inner in _expansions[key] ?? const <DeclRef>[])
            _intern(inner),
        ];

  List<BigInt> _entriesReachedFrom(
    List<int> entryKeys,
    List<List<int>> starts,
  ) {
    final edges = <int, List<int>>{};
    final pending = [...entryKeys, for (final keys in starts) ...keys];
    while (pending.isNotEmpty) {
      final key = pending.removeLast();
      if (!edges.containsKey(key)) {
        final next = edges[key] = _expansionKeys(key);
        pending.addAll(next);
      }
    }
    final component = _stronglyConnected<int>(edges);
    final nodesOf = <int, List<int>>{};
    for (final key in edges.keys) {
      nodesOf.putIfAbsent(component[key]!, () => []).add(key);
    }
    final bits = <int, BigInt>{};
    for (var n = 0; n < entryKeys.length; n++) {
      final c = component[entryKeys[n]]!;
      bits[c] = (bits[c] ?? BigInt.zero) | (BigInt.one << n);
    }
    // A component has a greater number than every component it reaches, so those are done when it is.
    for (var c = 0; c < nodesOf.length; c++) {
      var held = bits[c] ?? BigInt.zero;
      for (final key in nodesOf[c]!) {
        for (final child in edges[key]!) {
          final other = component[child]!;
          if (other != c) {
            held |= bits[other]!;
          }
        }
      }
      bits[c] = held;
    }
    return [
      for (final keys in starts)
        keys.fold(BigInt.zero, (held, key) => held | bits[component[key]!]!),
    ];
  }

  /// Compares two ASCII texts by their UTF-8 bytes.
  int _compareBytes(String a, String b) => a.compareTo(b);

  /// Closes [use], and every closed use that closing reaches, depth first in member order (OT-CAT-022). Each closed use is
  /// closed once for the whole catalog in [closed]: a use that is counted already adds nothing and reports nothing. A use
  /// that still names a type parameter is not closed here (the template that holds it is judged as it is declared). The
  /// one `generic-instantiation-limit` of the catalog is reported at [origin], the type expression whose closing first
  /// reaches a limit; a closed use that passes the first or the third limit stops the closing, and a member that passes
  /// the second closes nothing of its use. The work list is explicit, so a chain of templates does not use the stack.
  void _close(
    DeclRef use,
    String origin,
    Map<String, _RawType> templates,
    Map<String, DeclRef?> parents,
    Map<String, Map<_RawMember, TypeRef?>> memberTypes,
    Map<int, DeclRef> closed,
    void Function(TypeRef, void Function(DeclRef)) uses,
  ) {
    final pending = <DeclRef>[use];
    while (pending.isNotEmpty && !_countLimitReached) {
      final current = pending.removeLast();
      final template = templates[current.name];
      if (template == null ||
          current.args.length != template.parameters.length ||
          _namesParameter(current) ||
          _nonRegular.contains(template.name)) {
        continue;
      }
      final key = _intern(current);
      if (closed.containsKey(key)) {
        continue;
      }
      closed[key] = current;
      if (closed.length > _maxClosedUses) {
        _countLimitReached = true;
        _reportLimit(
          origin,
          'the catalog has more than $_maxClosedUses distinct closed uses: the check stops here (OT-CAT-022)',
        );
        break;
      }
      if (_parts(current, const {}) > _maxNodes) {
        _reportLimit(
          origin,
          "closing '${template.name}' leads to an expression of more than $_maxNodes parts: the check stops here (OT-CAT-022)",
        );
        _closureRefused.add(template.name);
        continue;
      }
      final bound = {
        for (var i = 0; i < template.parameters.length; i++)
          template.parameters[i]: current.args[i],
      };
      final sizes = {
        for (final entry in bound.entries)
          entry.key: _parts(entry.value, const {}),
      };
      final ownMembers = <TypeRef>[
        for (final m in template.members) ?memberTypes[template.name]![m],
      ];
      final members = <TypeRef>[...ownMembers, ?parents[template.name]];
      var refused = false;
      for (final type in members) {
        if (_parts(type, sizes) > _maxNodes) {
          _reportLimit(
            origin,
            "closing '${template.name}' leads to an expression of more than $_maxNodes parts: the check stops here (OT-CAT-022)",
          );
          refused = true;
          _closureRefused.add(template.name);
          break;
        }
        _closedParts += _parts(type, sizes);
        if (_closedParts > _maxParts) {
          _countLimitReached = true;
          _reportLimit(
            origin,
            'the closed members of the catalog have more than $_maxParts parts in all: the check stops here (OT-CAT-022)',
          );
          refused = true;
          break;
        }
      }
      if (refused) {
        continue;
      }
      final inners = <DeclRef>[];
      final innerKeys = <int>{};
      final madeMembers = <(TypeRef, bool)>[];
      _closedMembers[key] = madeMembers;
      for (var i = 0; i < members.length; i++) {
        final closedMember = members[i].substitute(bound);
        // The parent is the last of the members, and a union reached by it does not pull its cases (OT-CAT-111).
        madeMembers.add((closedMember, i < ownMembers.length));
        if (_withinDepth(closedMember, origin) == null) {
          continue;
        }
        uses(closedMember, (u) {
          final inner = templates[u.name];
          if (inner != null &&
              inner.parameters.length == u.args.length &&
              innerKeys.add(_intern(u))) {
            inners.add(u);
          }
        });
      }
      _expansions[key] = inners;
      _expansionTemplate[key] = template.name;
      // The stack pops the last pushed first: push in reverse so the first use of the first member is closed first.
      for (var i = inners.length - 1; i >= 0; i--) {
        pending.add(inners[i]);
      }
    }
  }

  /// The entries of `closedUses` that are closed uses, in order: the roots of the walk of OT-CAT-111 that no member names.
  final List<DeclRef> _entryUses = [];

  /// The closed members that closing a closed use made, by the number of the use, each with whether it is a member (and not
  /// the parent): what the walk of OT-CAT-111 walks, so that it makes no closed use of its own. A use that closing refused or
  /// did not reach has none.
  final Map<int, List<(TypeRef, bool)>> _closedMembers = {};

  /// The closed uses that closing a closed use once reaches, each once, by the number of the use (the closed uses that were closed;
  /// a use that closing refused has none).
  final Map<int, List<DeclRef>> _expansions = {};

  /// The template of each closed use of [_expansions], and the templates that closing refused for a member of more than 1,024
  /// parts: no use of such a template is taken to reach anything (the check of the reference stops closing the template).
  final Map<int, String> _expansionTemplate = {};
  final Set<String> _closureRefused = {};

  /// The numbers of the closed uses that the types, the services and the records name (every root but the entries of `closedUses`).
  final Set<int> _rootUses = {};

  final Map<String, int> _ids = {};
  final Map<TypeRef, int> _idOfNode = Map.identity();

  /// The number of the structure of [type]: equal for equal expressions, made from the numbers of its parts, so the text
  /// of an expression is never built (it can be millions of characters long, OT-CAT-022). A node is numbered once.
  int _intern(TypeRef type) {
    final known = _idOfNode[type];
    if (known != null) {
      return known;
    }
    final key = switch (type) {
      KindRef(:final kind) => 'K$kind',
      ParamRef(:final name) => 'P${_nameId(name)}',
      ListRef(:final item) => 'L${_intern(item)}',
      NullableRef(:final item) => 'N${_intern(item)}',
      MapRef(:final value, :final uuidKey) =>
        'M${uuidKey ? 1 : 0},${_intern(value)}',
      DeclRef(:final name, :final args) =>
        'D${_nameId(name)}:${[for (final a in args) _intern(a)].join(',')}',
    };
    final id = _ids.putIfAbsent(key, () => _ids.length);
    _idOfNode[type] = id;
    return id;
  }

  final Map<String, int> _nameIds = {};
  int _nameId(String name) => _nameIds.putIfAbsent(name, () => _nameIds.length);

  /// Reports the one `generic-instantiation-limit` of a catalog, at the first place that reaches a limit (OT-CAT-022).
  void _reportLimit(String path, String message) {
    if (_limitReported) {
      return;
    }
    _limitReported = true;
    _add('generic-instantiation-limit', path, message);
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
/// reached as a value does. The walk has no count of steps and no depth of its own and uses no stack of calls: it walks the
/// declared types and the closed members that closing made (OT-CAT-022), each type once per side, and it stops, as
/// [limited], at a closed use that closing refused or did not reach.
final class _ReachWalk {
  _ReachWalk(
    this._byName,
    this._parents,
    this._memberTypes,
    this._intern,
    this._closedMembers,
    this._isClosed,
  );

  final Map<String, _RawType> _byName;
  final Map<String, DeclRef?> _parents;
  final Map<String, Map<_RawMember, TypeRef?>> _memberTypes;
  final int Function(TypeRef) _intern;
  final Map<int, List<(TypeRef, bool)>> _closedMembers;

  /// Whether a use of a template is a closed use: it names declared types only and no type parameter.
  final bool Function(DeclRef) _isClosed;
  final Set<String> _expanded = {};
  final List<(TypeRef, bool, bool)> _work = [];

  final Set<String> requestNames = {};
  final Set<String> readNames = {};
  bool limited = false;

  void consider(OperationDecl operation) {
    final request = operation.shape != 'push';
    walk(operation.response, asValue: true, request: false);
    final body = operation.request;
    if (body != null) {
      walk(body, asValue: true, request: request);
    }
    for (final parameter in operation.parameters) {
      walk(parameter.type, asValue: true, request: request);
    }
  }

  void rootName(String name, {required bool request}) {
    walk(DeclRef(name), asValue: true, request: request);
  }

  /// Walks [expression] and everything it reaches.
  void walk(
    TypeRef expression, {
    required bool asValue,
    required bool request,
  }) {
    _push(expression, asValue, request);
    while (_work.isNotEmpty && !limited) {
      final (next, nextAsValue, nextRequest) = _work.removeLast();
      _process(next, nextAsValue, nextRequest);
    }
    _work.clear();
  }

  void _push(TypeRef expression, bool asValue, bool request) {
    if (!limited) {
      _work.add((expression, asValue, request));
    }
  }

  void _process(TypeRef expression, bool asValue, bool request) {
    switch (expression) {
      case ListRef(:final item) || NullableRef(:final item):
        _push(item, true, request);
      case MapRef(:final value):
        _push(value, true, request);
      case KindRef() || ParamRef():
        return;
      case DeclRef():
        _processNamed(expression, asValue, request);
    }
  }

  void _processNamed(DeclRef named, bool asValue, bool request) {
    final decl = _byName[named.name];
    if (decl == null || decl.isEnum) {
      return;
    }
    if (decl.isUnion) {
      if (named.args.isEmpty) {
        _walkUnion(decl, asValue: asValue, request: request);
      }
      return;
    }
    _walkObject(decl, named, request: request);
  }

  void _walkObject(_RawType obj, DeclRef named, {required bool request}) {
    if (obj.parameters.length != named.args.length ||
        !_expanded.add('${_side(request)}obj:${_intern(named)}')) {
      return;
    }
    _names(request).add(obj.name);
    if (obj.parameters.isEmpty) {
      final members = _memberTypes[obj.name];
      if (members != null) {
        for (final member in obj.members) {
          final type = members[member];
          if (type != null) {
            _push(type, true, request);
          }
        }
      }
      final parent = _parents[obj.name];
      if (parent != null) {
        _push(parent, false, request);
      }
      return;
    }
    // A use that names a type that is not declared, or a type parameter, is no closed use: the other rules report it.
    if (!_isClosed(named)) {
      return;
    }
    // A closed use that closing refused or did not reach stops the walk: every clientDefault is taken to be reachable from a
    // read, and the one `generic-instantiation-limit` is the finding of the closing.
    final closedMembers = _closedMembers[_intern(named)];
    if (closedMembers == null) {
      limited = true;
      return;
    }
    for (final (member, isMember) in closedMembers) {
      _push(member, isMember, request);
    }
  }

  void _walkUnion(
    _RawType union, {
    required bool asValue,
    required bool request,
  }) {
    final side = _side(request);
    if (asValue) {
      if (!_expanded.add('${side}uval:${union.name}')) {
        return;
      }
      _names(request).add(union.name);
      _walkUnionMembers(union, request: request);
      for (final c in union.cases) {
        _push(DeclRef(c.type), true, request);
      }
      return;
    }
    if (!_expanded.add('${side}upar:${union.name}')) {
      return;
    }
    _names(request).add(union.name);
    _walkUnionMembers(union, request: request);
  }

  void _walkUnionMembers(_RawType union, {required bool request}) {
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
        _push(type, true, request);
      }
    }
  }

  Set<String> _names(bool request) => request ? requestNames : readNames;

  static String _side(bool request) => request ? 'req:' : 'read:';
}

/// A type or a union base that the finite-value pass judges: the members and the parent it requires, with the position of
/// each type parameter it has.
final class _Requirer {
  _Requirer(this.parameters);

  /// The position of each type parameter of the template.
  final Map<String, int> parameters;

  /// The positions of the type parameters whose argument must have a finite value for a use of this template to have one.
  final Set<int> required = {};

  /// The uses of this template that the types judged so far require.
  final List<_RequiredUse> uses = [];
  final List<String> needs = [];
  final Set<String> needSet = {};
}

/// A use of a template inside a required member, and the arguments of it that are already required.
final class _RequiredUse {
  _RequiredUse(this.holder, this.use);

  final _Requirer holder;
  final DeclRef use;
  final Set<int> arguments = {};
}
