// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';

import 'catalog.dart';
import 'kind_codecs.dart';
import 'slot_codecs.dart';

/// The value of an object type: its members by wire name, each already the typed value of the
/// member's slot (a [NullValue] for a null).
final class ObjectValue {
  /// Creates the value of the members [members].
  const ObjectValue(this.members);

  /// The members by wire name.
  final Map<String, Object> members;
}

/// The value of a union: the case id and the members of the case.
final class UnionValue {
  /// Creates the value of the case [caseId] with [value].
  const UnionValue(this.caseId, this.value);

  /// The case id, the content of `$type`.
  final String caseId;

  /// The members of the case.
  final ObjectValue value;
}

/// A member of an object type with the codec of its slot, the type arguments already applied.
final class _Member {
  _Member(this.name, this.nullable, this.codec);

  final String name;
  final bool nullable;
  final KindCodec codec;
}

/// The codec of an enum or flags type: the underlying integer kind's codec, then the judgement of the
/// declared values by `WireEnums`, and a refusal recorded on the reader.
KindCodec enumCodec(EnumDef def) {
  final underlying = kindCodec(def.underlying);
  if (underlying == null) {
    throw FormatException('no codec for the underlying kind ${def.underlying}');
  }
  // A `uint64` value is a `Uint64`; both checks judge its 64-bit pattern.
  int bits(Object value) => value is Uint64 ? value.bits : value as int;
  WireReason check(Object value) => def.flags
      ? WireEnums.checkFlags(bits(value), def.values)
      : WireEnums.checkEnum(bits(value), def.values);
  return KindCodec(
    parse: underlying.parse,
    writeMsgPack: (w, v) {
      final reason = check(v);
      return reason == WireReason.none ? underlying.writeMsgPack(w, v) : reason;
    },
    readMsgPack: (r) {
      final value = underlying.readMsgPack(r);
      if (value == null) {
        return null;
      }
      final reason = check(value);
      return reason == WireReason.none ? value : r.refuse(reason);
    },
    writeJson: (w, v) {
      final reason = check(v);
      return reason == WireReason.none ? underlying.writeJson(w, v) : reason;
    },
    readJson: (r) {
      final value = underlying.readJson(r);
      if (value == null) {
        return null;
      }
      final reason = check(value);
      return reason == WireReason.none ? value : r.refuse(reason);
    },
  );
}

/// The members of [type] with their slot codecs, in position order.
List<_Member> _bind(
  Catalog catalog,
  String type,
  Map<String, TypeExpr> parameters,
) => [
  for (final m in catalog.membersOf(type))
    _bindMember(catalog, type, m, parameters),
];

_Member _bindMember(
  Catalog catalog,
  String type,
  MemberDecl member,
  Map<String, TypeExpr> parameters,
) {
  final expr = TypeExpr.parse(member.type).substitute(parameters);
  final codec = codecOf(expr, catalog);
  if (codec == null) {
    throw FormatException(
      'no codec for the member $type.${member.name}: $expr',
    );
  }
  return _Member(member.name, expr.name == 'nullable', codec);
}

ObjectValue _parseMembers(
  List<_Member> members,
  Map<String, Object?> vectorValue,
  Set<String> skip,
) {
  final values = <String, Object>{};
  for (final raw in vectorValue['members']! as List<Object?>) {
    final entry = raw! as Map<String, Object?>;
    final name = entry['name']! as String;
    if (skip.contains(name)) {
      continue;
    }
    final member = members.singleWhere(
      (m) => m.name == name,
      orElse: () => throw FormatException('the type has no member $name'),
    );
    final value = entry['value']! as Map<String, Object?>;
    values[name] = value.containsKey('null')
        ? NullValue.instance
        : member.codec.parse(value);
  }
  return ObjectValue(values);
}

/// The value of the member [name] of [v]; a value without it is a bug of the vector, not an input.
Object _member(ObjectValue v, String name) =>
    v.members[name] ?? (throw FormatException('the value has no member $name'));

/// Writes the members of an object as the JSON text between its braces, and the closing brace.
WireReason _writeJsonMembers(
  JsonWriter w,
  List<_Member> members,
  ObjectValue v,
) {
  for (final member in members) {
    final value = _member(v, member.name);
    var reason = w.writeMemberName(member.name);
    if (reason != WireReason.none) {
      return reason;
    }
    // Dart's type system keeps a null out of a non-nullable member of generated code; the catalog
    // interpreter has to play that part.
    if (value is NullValue && !member.nullable) {
      return WireReason.nullNotAllowed;
    }
    reason = member.codec.writeJson(w, value);
    if (reason != WireReason.none) {
      return reason;
    }
  }
  w.writeObjectEnd();
  return WireReason.none;
}

ObjectValue? _readJsonMembers(JsonReader r, List<_Member> members) {
  final names = [for (final m in members) m.name];
  final values = <String, Object>{};
  for (var i = 0; i < members.length; i++) {
    if (!r.readMemberName(names, i)) {
      return null;
    }
    final value = members[i].codec.readJson(r);
    if (value == null) {
      return null;
    }
    values[members[i].name] = value;
  }
  return r.endObject(names) ? ObjectValue(values) : null;
}

/// Writes the members of an object in position order as the items of the array its header opened
/// (OT-WIRE-520), then closes the array.
WireReason _writeMsgPackMembers(
  MessagePackWriter w,
  List<_Member> members,
  ObjectValue v,
) {
  for (final member in members) {
    final value = _member(v, member.name);
    if (value is NullValue && !member.nullable) {
      return WireReason.nullNotAllowed;
    }
    final reason = member.codec.writeMsgPack(w, value);
    if (reason != WireReason.none) {
      return reason;
    }
  }
  w.endContainer();
  return WireReason.none;
}

ObjectValue? _readMsgPackMembers(MessagePackReader r, List<_Member> members) {
  final values = <String, Object>{};
  for (final member in members) {
    final value = member.codec.readMsgPack(r);
    if (value == null) {
      return null;
    }
    values[member.name] = value;
  }
  r.endContainer();
  return ObjectValue(values);
}

bool _sameMembers(ObjectValue a, ObjectValue b, List<_Member> members) =>
    members.every(
      (m) =>
          a.members[m.name] != null &&
          b.members[m.name] != null &&
          m.codec.same(a.members[m.name]!, b.members[m.name]!),
    );

/// The codec of an object type: a MessagePack array of one item per member in position order
/// (OT-WIRE-520), a JSON object keyed by wire name in the same order (OT-WIRE-525). [args] are the type
/// arguments of a generic type. Everything it does with the wire is a call of the reader and writer
/// object primitives in position order; the catalog only says which calls and in what order.
KindCodec objectCodec(Catalog catalog, ObjectDef def, List<TypeExpr> args) {
  if (args.length != def.parameters.length) {
    throw FormatException(
      '${def.decl.name} takes ${def.parameters.length} type arguments, not ${args.length}',
    );
  }
  final parameters = {
    for (var i = 0; i < args.length; i++) def.parameters[i]: args[i],
  };
  // Bound on first use, so a type may mention itself.
  late final members = _bind(catalog, def.decl.name, parameters);
  return KindCodec(
    parse: (v) => _parseMembers(members, v, const {}),
    writeMsgPack: (w, v) {
      final reason = w.writeArrayHeader(members.length);
      return reason == WireReason.none
          ? _writeMsgPackMembers(w, members, v as ObjectValue)
          : reason;
    },
    readMsgPack: (r) =>
        r.beginObject(members.length) ? _readMsgPackMembers(r, members) : null,
    writeJson: (w, v) {
      final reason = w.writeObjectStart();
      return reason == WireReason.none
          ? _writeJsonMembers(w, members, v as ObjectValue)
          : reason;
    },
    readJson: (r) => r.beginObject() ? _readJsonMembers(r, members) : null,
    same: (a, b) => _sameMembers(a as ObjectValue, b as ObjectValue, members),
  );
}

/// The codec of a union: a MessagePack array of the case tag and the members of the case (OT-WIRE-530),
/// a JSON object with `$type` first and then the members of the case. The cases of [def] are in tag
/// order, so a tag is the index of the case.
KindCodec unionCodec(Catalog catalog, UnionDef def) {
  final ids = [for (final c in def.cases) c.id];
  late final cases = [
    for (final c in def.cases) _bind(catalog, c.type, const {}),
  ];
  late final memberCounts = [for (final c in cases) c.length];
  return KindCodec(
    parse: (v) {
      final entries = (v['members']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final first = entries.first;
      if (first['name'] != r'$type') {
        throw const FormatException(r'a union value starts with $type');
      }
      final id = (first['value']! as Map<String, Object?>)['text']! as String;
      return UnionValue(
        id,
        _parseMembers(cases[ids.indexOf(id)], v, {r'$type'}),
      );
    },
    writeMsgPack: (w, v) {
      final union = v as UnionValue;
      final tag = ids.indexOf(union.caseId);
      final reason = w.writeUnionStart(tag, memberCounts[tag]);
      return reason == WireReason.none
          ? _writeMsgPackMembers(w, cases[tag], union.value)
          : reason;
    },
    readMsgPack: (r) {
      final tag = r.readUnionStart(memberCounts);
      if (tag == null) {
        return null;
      }
      final value = _readMsgPackMembers(r, cases[tag]);
      return value == null ? null : UnionValue(ids[tag], value);
    },
    writeJson: (w, v) {
      final union = v as UnionValue;
      final reason = w.writeUnionStart(union.caseId);
      return reason == WireReason.none
          ? _writeJsonMembers(w, cases[ids.indexOf(union.caseId)], union.value)
          : reason;
    },
    readJson: (r) {
      final index = r.readUnionStart(ids);
      if (index == null) {
        return null;
      }
      final value = _readJsonMembers(r, cases[index]);
      return value == null ? null : UnionValue(ids[index], value);
    },
    same: (a, b) {
      final left = a as UnionValue;
      final right = b as UnionValue;
      return left.caseId == right.caseId &&
          _sameMembers(
            left.value,
            right.value,
            cases[ids.indexOf(left.caseId)],
          );
    },
  );
}

/// The codec of the `json` kind: a MessagePack value tree (OT-WIRE-540, 541) or a JSON one.
KindCodec jsonTreeCodec() => KindCodec(
  parse: _parseTree,
  writeMsgPack: (w, v) => w.writeJsonValue(v as JsonValue),
  readMsgPack: (r) => r.readJsonValue(),
  writeJson: (w, v) => w.writeJsonValue(v as JsonValue),
  readJson: (r) => r.readJsonValue(),
);

JsonValue _parseTree(Map<String, Object?> v) {
  if (v.containsKey('null')) {
    return JsonNull.instance;
  }
  if (v.containsKey('bool')) {
    return JsonBoolean(v['bool']! as bool);
  }
  if (v.containsKey('int')) {
    return JsonInteger(int.parse(v['int']! as String));
  }
  if (v.containsKey('bits')) {
    final scratch = ByteData(8)
      ..setInt64(0, hexToPattern(v['bits']! as String));
    return JsonNumber(scratch.getFloat64(0));
  }
  if (v.containsKey('text') || v.containsKey('utf16')) {
    return JsonString(kindCodec('string')!.parse(v) as String);
  }
  if (v.containsKey('items')) {
    return JsonArray([
      for (final item in v['items']! as List<Object?>)
        _parseTree(item! as Map<String, Object?>),
    ]);
  }
  if (v.containsKey('members')) {
    return JsonObject([
      for (final m in v['members']! as List<Object?>)
        MapEntry(
          (m! as Map<String, Object?>)['name']! as String,
          _parseTree(
            (m as Map<String, Object?>)['value']! as Map<String, Object?>,
          ),
        ),
    ]);
  }
  if (v.containsKey('nested')) {
    return _nestedTree(v);
  }
  throw FormatException('not a json tree value: $v');
}

/// `{"nested": n, "shape": ..., "leaf": ...}`: n containers, one item or one member named `a` per
/// level, the innermost empty or holding the leaf; the shape names the container of each level from
/// the outermost (`list`, `map`, `list-map`, `map-list`).
JsonValue _nestedTree(Map<String, Object?> v) {
  final kinds = (v['shape'] as String? ?? 'list').split('-');
  final levels = v['nested']! as int;
  final leaf = v['leaf'] as Map<String, Object?>?;
  JsonValue? inner = leaf == null ? null : _parseTree(leaf);
  for (var level = levels - 1; level >= 0; level--) {
    final isMap = kinds[level % kinds.length] == 'map';
    inner = isMap
        ? JsonObject([if (inner != null) MapEntry('a', inner)])
        : JsonArray([?inner]);
  }
  return inner!;
}
