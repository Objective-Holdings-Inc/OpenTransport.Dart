// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'lossless_json.dart';

/// A type expression of a vector slot: a name with type arguments, such as `int32`,
/// `nullable<int32>`, `list<Flat5>` or `Page<int32>`.
final class TypeExpr {
  /// Creates the expression [name] with its [args].
  const TypeExpr(this.name, [this.args = const []]);

  /// Parses [text]; throws a [FormatException] when it is not an expression.
  factory TypeExpr.parse(String text) {
    final parser = _ExprParser(text);
    final expr = parser.expression();
    if (parser.index != text.length) {
      throw FormatException('unexpected text in the type expression', text);
    }
    return expr;
  }

  /// The type's name or the name of a type parameter.
  final String name;

  /// The type arguments, empty for a plain name.
  final List<TypeExpr> args;

  /// The expression with every type parameter of [bound] replaced by its argument.
  TypeExpr substitute(Map<String, TypeExpr> bound) =>
      bound[name] ??
      TypeExpr(name, [for (final a in args) a.substitute(bound)]);

  @override
  String toString() => args.isEmpty ? name : '$name<${args.join(',')}>';
}

final class _ExprParser {
  _ExprParser(this._text);

  final String _text;
  int index = 0;

  TypeExpr expression() {
    final start = index;
    while (index < _text.length && !'<>,'.contains(_text[index])) {
      index++;
    }
    final name = _text.substring(start, index);
    if (name.isEmpty) {
      throw FormatException('a type expression needs a name', _text, start);
    }
    final args = <TypeExpr>[];
    if (index < _text.length && _text[index] == '<') {
      index++;
      args.add(expression());
      while (index < _text.length && _text[index] == ',') {
        index++;
        args.add(expression());
      }
      if (index >= _text.length || _text[index] != '>') {
        throw FormatException('a type argument list needs its >', _text, index);
      }
      index++;
    }
    return TypeExpr(name, args);
  }
}

/// A member as a catalog or a diagnostics case declares it.
final class MemberDecl {
  /// Creates a member declaration.
  const MemberDecl(this.name, this.type, {this.order, this.position});

  /// The wire name.
  final String name;

  /// The member's type expression, as text.
  final String type;

  /// The explicit order (OT-WIRE-523), or null.
  final int? order;

  /// The position the catalog carries (OT-WIRE-524), or null.
  final int? position;
}

/// An object type as a catalog or a diagnostics case declares it: its own members only.
final class TypeDecl {
  /// Creates a type declaration.
  const TypeDecl(this.name, this.members, {this.parent});

  /// The type's name.
  final String name;

  /// The base type's name, or null for a root type.
  final String? parent;

  /// The members this class declares, in any order.
  final List<MemberDecl> members;
}

/// A union as a diagnostics case declares it: its name and the id and object type of each case.
final class UnionDecl {
  /// Creates a union declaration.
  const UnionDecl(this.name, this.cases);

  /// The union's name.
  final String name;

  /// The case ids and the names of the object types they hold.
  final List<({String id, String type})> cases;
}

/// The members of [type] in position order (OT-WIRE-523), whole chain included, root first: per level
/// the members with an explicit order, ascending by order, then the others, ascending by the bytes of
/// their name. A wire name is ASCII (OT-WIRE-527), so comparing code units is comparing bytes.
List<MemberDecl> memberOrder(String type, Map<String, TypeDecl> types) {
  final chain = <TypeDecl>[];
  for (String? name = type; name != null; name = types[name]!.parent) {
    chain.insert(0, types[name]!);
  }
  final result = <MemberDecl>[];
  for (final level in chain) {
    final ordered = [
      for (final m in level.members)
        if (m.order != null) m,
    ]..sort((a, b) => a.order!.compareTo(b.order!));
    final unordered = [
      for (final m in level.members)
        if (m.order == null) m,
    ]..sort((a, b) => a.name.compareTo(b.name));
    result
      ..addAll(ordered)
      ..addAll(unordered);
  }
  return result;
}

final RegExp _wireName = RegExp(r'^[a-z][A-Za-z0-9]*$');

/// What a generator refuses when it builds a catalog from [types] and [unions] (OT-WIRE-523, 524,
/// 527): the code of the first diagnostic, or null when the types are accepted. The order of the
/// checks is: a wire name outside `^[a-z][A-Za-z0-9]*$` (`invalid-member-name`), a union case id
/// outside it (`invalid-case-id`, the id of a case is a wire name too), a negative order (`negative-order`),
/// two members of one level with the same order (`duplicate-order`), a wire name twice in one
/// inheritance chain (`duplicate-member-name`), then the positions the catalog carries
/// (`invalid-position`: any member has one and they differ from the ranks). A map whose key is of any
/// kind other than `string` or `uuid`, anywhere in the type expression of a member, is
/// `invalid-map-key` (OT-WIRE-514).
String? diagnose(List<TypeDecl> types, {List<UnionDecl> unions = const []}) {
  final byName = {for (final t in types) t.name: t};
  for (final type in types) {
    for (final m in type.members) {
      if (!_wireName.hasMatch(m.name)) {
        return 'invalid-member-name';
      }
    }
  }
  for (final union in unions) {
    for (final c in union.cases) {
      if (!_wireName.hasMatch(c.id)) {
        return 'invalid-case-id';
      }
    }
  }
  for (final type in types) {
    for (final m in type.members) {
      if ((m.order ?? 0) < 0) {
        return 'negative-order';
      }
    }
    final orders = [
      for (final m in type.members)
        if (m.order != null) m.order,
    ];
    if (orders.length != orders.toSet().length) {
      return 'duplicate-order';
    }
  }
  for (final type in types) {
    final names = [for (final m in memberOrder(type.name, byName)) m.name];
    if (names.length != names.toSet().length) {
      return 'duplicate-member-name';
    }
  }
  for (final type in types) {
    for (final m in type.members) {
      if (_hasInvalidMapKey(TypeExpr.parse(m.type))) {
        return 'invalid-map-key';
      }
    }
  }
  for (final type in types) {
    final ranked = memberOrder(type.name, byName);
    final carried = [
      for (final m in type.members)
        if (m.position != null) m,
    ];
    if (carried.isEmpty) {
      continue;
    }
    if (carried.length != type.members.length) {
      return 'invalid-position';
    }
    for (final m in carried) {
      if (ranked.indexWhere((r) => r.name == m.name) != m.position) {
        return 'invalid-position';
      }
    }
  }
  return null;
}

/// Whether [expr] holds a `map` whose key is of a kind other than `string` (the one-argument form)
/// or `uuid`, at any depth. A key is a kind, never a type parameter or a type with arguments.
bool _hasInvalidMapKey(TypeExpr expr) {
  if (expr.name == 'map' && expr.args.length == 2) {
    final key = expr.args.first;
    if (key.args.isNotEmpty || (key.name != 'string' && key.name != 'uuid')) {
      return true;
    }
  }
  return expr.args.any(_hasInvalidMapKey);
}

/// An enum or flags type of the fixture.
final class EnumDef {
  /// Creates an enum definition.
  const EnumDef(this.name, this.underlying, this.values, {required this.flags});

  /// The type's name.
  final String name;

  /// The underlying integer kind.
  final String underlying;

  /// The declared values as 64-bit patterns: a `uint64` member from 2^63 up is its negative pattern,
  /// the form `WireEnums` takes.
  final List<int> values;

  /// Whether the type is a flags type.
  final bool flags;
}

/// A union of the fixture: its case ids with the object type of each case.
final class UnionDef {
  /// Creates a union definition.
  const UnionDef(this.name, this.cases);

  /// The union's name.
  final String name;

  /// The case ids, in tag order, with the name of the object type each holds.
  final List<({String id, String type})> cases;
}

/// An object type of the fixture with its parameters.
final class ObjectDef {
  /// Creates an object definition.
  const ObjectDef(this.decl, this.parameters);

  /// The declaration: name, base and own members.
  final TypeDecl decl;

  /// The names of the type parameters.
  final List<String> parameters;
}

/// The fixture catalog (`conformance/catalog/objects.catalog.json`, a catalog document), with the position of every member
/// checked against the rank the runner computes from OT-WIRE-523.
final class Catalog {
  Catalog._(this._objects, this._enums, this._unions, this._declarations);

  /// Reads the fixture text. Throws a [FormatException] naming every member whose `position` differs
  /// from its rank: a disagreement between the fixture and the rule fails the runner.
  factory Catalog.parse(String text) {
    final fixture = parseLosslessJson(text)! as Map<String, Object?>;
    final objects = <String, ObjectDef>{};
    final enums = <String, EnumDef>{};
    final unions = <String, UnionDef>{};
    final unionLevels = <String, TypeDecl>{};
    final tagDisagreements = <String>[];
    for (final raw in fixture['types']! as List<Object?>) {
      final type = raw! as Map<String, Object?>;
      final name = type['name']! as String;
      switch (type['entry']) {
        case 'object':
          objects[name] = ObjectDef(
            TypeDecl(name, [
              for (final m in type['members']! as List<Object?>)
                _member(m! as Map<String, Object?>),
            ], parent: type['parent'] as String?),
            [...?(type['parameters'] as List<Object?>?)?.cast<String>()],
          );
        case 'enum':
          enums[name] = EnumDef(name, type['underlying']! as String, [
            for (final m in type['members']! as List<Object?>)
              _declaredBits((m! as Map<String, Object?>)['value']! as BigInt),
          ], flags: type['flags'] == true);
        case 'union':
          // A union is the abstract base of its cases (OT-CAT-040): its own members are the first level of every case.
          unionLevels[name] = TypeDecl(name, [
            for (final m in (type['members'] as List<Object?>?) ?? const [])
              _member(m! as Map<String, Object?>),
          ]);
          // The tag of a case is the rank of its id by UTF-8 bytes (OT-WIRE-530); a case id is
          // ASCII (OT-WIRE-527), so comparing code units is comparing bytes. The fixture's tag must
          // be that rank, as its positions must be the ranks of OT-WIRE-523.
          final cases = [
            for (final c in type['cases']! as List<Object?>)
              c! as Map<String, Object?>,
          ]..sort((a, b) => (a['id']! as String).compareTo(b['id']! as String));
          for (var rank = 0; rank < cases.length; rank++) {
            if (_int(cases[rank]['tag']) != rank) {
              tagDisagreements.add(
                '$name.${cases[rank]['id']}: the fixture says tag ${cases[rank]['tag']}, '
                'OT-WIRE-530 ranks it $rank',
              );
            }
          }
          unions[name] = UnionDef(name, [
            for (final c in cases)
              (id: c['id']! as String, type: c['type']! as String),
          ]);
        default:
          throw FormatException('unknown catalog entry ${type['entry']}');
      }
    }
    final declarations = {
      for (final o in objects.values) o.decl.name: o.decl,
      ...unionLevels,
    };
    final disagreements = [...tagDisagreements];
    for (final decl in declarations.values) {
      final ranked = memberOrder(decl.name, declarations);
      for (final m in decl.members) {
        final rank = ranked.indexWhere((r) => r.name == m.name);
        if (m.position != rank) {
          disagreements.add(
            '${decl.name}.${m.name}: the fixture says position ${m.position}, OT-WIRE-523 ranks it $rank',
          );
        }
      }
    }
    if (disagreements.isNotEmpty) {
      throw FormatException(
        'the fixture positions and tags disagree with OT-WIRE-523 and 530:\n${disagreements.join('\n')}',
      );
    }
    return Catalog._(objects, enums, unions, declarations);
  }

  /// The 64-bit pattern of a declared member value: a JSON integer, read exactly as a [BigInt], so a `uint64` member
  /// at 2^63 or above keeps its bits.
  static int _declaredBits(BigInt value) => value.toSigned(64).toInt();

  /// A small JSON integer of the catalog (`order`, `position`, `tag`), or null when the key is absent.
  static int? _int(Object? value) {
    final big = value as BigInt?;
    if (big != null && !big.isValidInt) {
      throw FormatException('a small integer was expected, not $big');
    }
    return big?.toInt();
  }

  static MemberDecl _member(Map<String, Object?> m) => MemberDecl(
    m['name']! as String,
    m['type']! as String,
    order: _int(m['order']),
    position: _int(m['position']),
  );

  final Map<String, ObjectDef> _objects;
  final Map<String, EnumDef> _enums;
  final Map<String, UnionDef> _unions;
  final Map<String, TypeDecl> _declarations;

  /// The object type [name], or null.
  ObjectDef? object(String name) => _objects[name];

  /// The enum or flags type [name], or null.
  EnumDef? enumType(String name) => _enums[name];

  /// The union [name], or null.
  UnionDef? union(String name) => _unions[name];

  /// The members of the object type [name] in position order, whole chain included.
  List<MemberDecl> membersOf(String name) => memberOrder(name, _declarations);
}
