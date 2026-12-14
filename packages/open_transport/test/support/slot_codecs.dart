// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/open_transport.dart';
import 'package:uuid/uuid_value.dart';

import 'catalog.dart';
import 'kind_codecs.dart';
import 'object_codecs.dart';

/// The value of a nullable slot that holds null (the vector value `{"null": true}`).
final class NullValue {
  const NullValue._();

  /// The one null.
  static const NullValue instance = NullValue._();
}

/// The value `{"nested": n}` of a `list<json>` or `map<json>` slot: n containers (arrays, or maps
/// with one member named `a`), each holding the next, the innermost empty.
final class NestedTree {
  /// Creates the value of [levels] nested containers, maps when [isMap].
  const NestedTree(this.levels, {required this.isMap});

  /// The number of containers.
  final int levels;

  /// Whether the containers are maps rather than arrays.
  final bool isMap;

  @override
  bool operator ==(Object other) =>
      other is NestedTree && other.levels == levels && other.isMap == isMap;

  @override
  int get hashCode => Object.hash(levels, isMap);
}

/// The entries of a map value in wire order.
final class MapValue {
  /// Creates a map value.
  const MapValue(this.entries);

  /// The key and value of each entry, in wire order: the key is a `String` for a map with `string`
  /// keys and a `UuidValue` for a map with `uuid` keys.
  final List<(Object, Object)> entries;
}

/// The codec of the slot a vector names: a scalar kind, `list<T>`, `map<T>` (string keys),
/// `map<uuid,T>` or `nullable<T>` of another slot, the `list<json>` and `map<json>` of the depth vectors, the `json` kind, and with a
/// [catalog] its enums, flags, objects, generics and unions. Null when this package has none.
KindCodec? slotCodec(String kind, String? slot, [Catalog? catalog]) =>
    codecOf(TypeExpr.parse(slot ?? kind), catalog);

/// The codec of the type expression [expr], or null when this package has none.
KindCodec? codecOf(TypeExpr expr, Catalog? catalog) {
  final args = expr.args;
  if (args.length == 1 && args.single.name == 'json') {
    switch (expr.name) {
      case 'list':
        return _nestedTree(isMap: false);
      case 'map':
        return _nestedTree(isMap: true);
    }
  }
  if (expr.name == 'map' && args.length == 2) {
    // The only key kinds are string (the one-argument form) and uuid (OT-WIRE-511, 513, 514).
    final value = args.first.name == 'uuid' && args.first.args.isEmpty
        ? codecOf(args.last, catalog)
        : null;
    return value == null ? null : _map(value, uuidKeys: true);
  }
  switch (expr.name) {
    case 'list' || 'map' || 'nullable':
      final inner = args.length == 1 ? codecOf(args.single, catalog) : null;
      if (inner == null) {
        return null;
      }
      return switch (expr.name) {
        'list' => _list(inner),
        'map' => _map(inner),
        _ => _nullable(inner),
      };
    case 'json':
      return jsonTreeCodec();
  }
  if (catalog == null) {
    return args.isEmpty ? kindCodec(expr.name) : null;
  }
  final object = catalog.object(expr.name);
  if (object != null) {
    return objectCodec(catalog, object, args);
  }
  final enumType = catalog.enumType(expr.name);
  if (enumType != null && args.isEmpty) {
    return enumCodec(enumType);
  }
  final union = catalog.union(expr.name);
  if (union != null && args.isEmpty) {
    return unionCodec(catalog, union);
  }
  return args.isEmpty ? kindCodec(expr.name) : null;
}

/// The container the vector value `{"nested": n}` of a typed slot holds: one item or member per
/// level, taken from the slot's own nesting. `shape` names the container of each level from the
/// outermost (`list`, the default, `map`, `list-map` or `map-list`), and `leaf` is the one value the
/// innermost container holds. This returns that item or member as the value the next level parses,
/// or the leaf, or nothing for an empty innermost container.
List<Map<String, Object?>> _nestedChild(
  Map<String, Object?> v, {
  required bool isMap,
}) {
  final shape = v['shape'] as String? ?? 'list';
  final kinds = shape.split('-');
  if (kinds.first != (isMap ? 'map' : 'list')) {
    throw FormatException(
      'the shape $shape does not start with a ${isMap ? 'map' : 'list'}',
    );
  }
  final levels = v['nested']! as int;
  final leaf = v['leaf'] as Map<String, Object?>?;
  if (levels == 1) {
    return [?leaf];
  }
  return [
    {
      ...v,
      'nested': levels - 1,
      'shape': kinds.length == 2 ? '${kinds[1]}-${kinds[0]}' : shape,
    },
  ];
}

KindCodec _list(KindCodec element) => KindCodec(
  parse: (v) => [
    for (final item
        in v.containsKey('nested')
            ? _nestedChild(v, isMap: false)
            : (v['items']! as List<Object?>).cast<Map<String, Object?>>())
      element.parse(item),
  ],
  writeMsgPack: (w, v) {
    final items = v as List<Object>;
    var reason = w.writeArrayHeader(items.length);
    for (var i = 0; reason == WireReason.none && i < items.length; i++) {
      reason = element.writeMsgPack(w, items[i]);
    }
    if (reason == WireReason.none) {
      w.endContainer();
    }
    return reason;
  },
  readMsgPack: (r) {
    final count = r.readArrayHeader();
    if (count == null) {
      return null;
    }
    final items = <Object>[];
    for (var i = 0; i < count; i++) {
      final item = element.readMsgPack(r);
      if (item == null) {
        return null;
      }
      items.add(item);
    }
    r.endContainer();
    return items;
  },
  writeJson: (w, v) {
    final items = v as List<Object>;
    var reason = w.writeArrayStart();
    for (var i = 0; reason == WireReason.none && i < items.length; i++) {
      reason = element.writeJson(w, items[i]);
    }
    if (reason == WireReason.none) {
      w.writeArrayEnd();
    }
    return reason;
  },
  readJson: (r) {
    var more = r.readArrayStart();
    final items = <Object>[];
    while (more != null && more) {
      final item = element.readJson(r);
      if (item == null) {
        return null;
      }
      items.add(item);
      more = r.readArrayNext();
    }
    return more == null ? null : items;
  },
  same: (a, b) {
    final left = a as List<Object>;
    final right = b as List<Object>;
    return left.length == right.length &&
        [for (var i = 0; i < left.length; i++) element.same(left[i], right[i])]
            .every((same) => same);
  },
);

KindCodec _map(KindCodec element, {bool uuidKeys = false}) => KindCodec(
  parse: (v) => MapValue([
    if (v.containsKey('nested'))
      for (final child in _nestedChild(v, isMap: true))
        ('a', element.parse(child))
    else
      for (final member in v['members']! as List<Object?>)
        (
          uuidKeys
              ? UuidValue.raw(
                  (member! as Map<String, Object?>)['name']! as String,
                )
              : (member! as Map<String, Object?>)['name']! as String,
          element.parse(
            (member as Map<String, Object?>)['value']! as Map<String, Object?>,
          ),
        ),
  ]),
  writeMsgPack: (w, v) {
    final entries = (v as MapValue).entries;
    var reason = w.writeMapHeader(entries.length);
    for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
      reason = uuidKeys
          ? w.writeMapUuidKey(entries[i].$1 as UuidValue)
          : w.writeMapKey(entries[i].$1 as String);
      if (reason == WireReason.none) {
        reason = element.writeMsgPack(w, entries[i].$2);
      }
    }
    if (reason == WireReason.none) {
      w.endContainer();
    }
    return reason;
  },
  readMsgPack: (r) {
    final count = r.readMapHeader();
    if (count == null) {
      return null;
    }
    final entries = <(Object, Object)>[];
    for (var i = 0; i < count; i++) {
      final key = uuidKeys ? r.readMapUuidKey() : r.readMapKey();
      final value = key == null ? null : element.readMsgPack(r);
      if (value == null) {
        return null;
      }
      entries.add((key!, value));
    }
    r.endContainer();
    return MapValue(entries);
  },
  writeJson: (w, v) {
    final entries = (v as MapValue).entries;
    var reason = w.writeObjectStart();
    for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
      reason = uuidKeys
          ? w.writeMapUuidKey(entries[i].$1 as UuidValue)
          : w.writeMapKey(entries[i].$1 as String);
      if (reason == WireReason.none) {
        reason = element.writeJson(w, entries[i].$2);
      }
    }
    if (reason == WireReason.none) {
      w.writeObjectEnd();
    }
    return reason;
  },
  readJson: (r) {
    var more = r.readObjectStart();
    final entries = <(Object, Object)>[];
    while (more != null && more) {
      final key = uuidKeys ? r.readMapUuidKey() : r.readMapKey();
      final value = key == null ? null : element.readJson(r);
      if (value == null) {
        return null;
      }
      entries.add((key!, value));
      more = r.readObjectNext();
    }
    return more == null ? null : MapValue(entries);
  },
  same: (a, b) {
    final left = (a as MapValue).entries;
    final right = (b as MapValue).entries;
    return left.length == right.length &&
        [
          for (var i = 0; i < left.length; i++)
            left[i].$1 == right[i].$1 && element.same(left[i].$2, right[i].$2),
        ].every((same) => same);
  },
);

KindCodec _nullable(KindCodec element) => KindCodec(
  parse: (v) => v.containsKey('null') ? NullValue.instance : element.parse(v),
  writeMsgPack: (w, v) {
    if (v is NullValue) {
      w.writeNull();
      return WireReason.none;
    }
    return element.writeMsgPack(w, v);
  },
  readMsgPack: (r) =>
      r.consumeNull() ? NullValue.instance : element.readMsgPack(r),
  writeJson: (w, v) {
    if (v is NullValue) {
      w.writeNull();
      return WireReason.none;
    }
    return element.writeJson(w, v);
  },
  readJson: (r) => r.consumeNull() ? NullValue.instance : element.readJson(r),
  same: (a, b) => a is NullValue || b is NullValue
      ? a is NullValue && b is NullValue
      : element.same(a, b),
);

/// `list<json>` and `map<json>` as the depth vectors use them: containers nested to a depth, one
/// member per level (a map's member is named `a`), the innermost empty.
KindCodec _nestedTree({required bool isMap}) => KindCodec(
  parse: (v) {
    final shape = v['shape'] as String? ?? 'list';
    if (shape != (isMap ? 'map' : 'list')) {
      throw FormatException(
        'the shape $shape does not fit a json tree of ${isMap ? 'maps' : 'lists'}',
      );
    }
    if (v.containsKey('leaf')) {
      throw const FormatException('a json tree holds no leaf value');
    }
    return NestedTree(v['nested']! as int, isMap: isMap);
  },
  writeMsgPack: (w, v) {
    final levels = (v as NestedTree).levels;
    var reason = WireReason.none;
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      final count = i < levels - 1 ? 1 : 0;
      reason = isMap ? w.writeMapHeader(count) : w.writeArrayHeader(count);
      if (reason == WireReason.none && count == 1 && isMap) {
        reason = w.writeMapKey('a');
      }
    }
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      w.endContainer();
    }
    return reason;
  },
  readMsgPack: (r) {
    var levels = 0;
    while (true) {
      final count = isMap ? r.readMapHeader() : r.readArrayHeader();
      if (count == null) {
        return null;
      }
      levels++;
      if (count == 0) {
        break;
      }
      if (isMap && r.readMapKey() != 'a') {
        throw const FormatException('a json tree map member is named a');
      }
    }
    for (var i = 0; i < levels; i++) {
      r.endContainer();
    }
    return NestedTree(levels, isMap: isMap);
  },
  writeJson: (w, v) {
    final levels = (v as NestedTree).levels;
    var reason = WireReason.none;
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      reason = isMap ? w.writeObjectStart() : w.writeArrayStart();
      if (reason == WireReason.none && i < levels - 1 && isMap) {
        reason = w.writeMapKey('a');
      }
    }
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      if (isMap) {
        w.writeObjectEnd();
      } else {
        w.writeArrayEnd();
      }
    }
    return reason;
  },
  readJson: (r) {
    var levels = 0;
    while (true) {
      final hasItems = isMap ? r.readObjectStart() : r.readArrayStart();
      if (hasItems == null) {
        return null;
      }
      levels++;
      if (!hasItems) {
        break;
      }
      if (isMap && r.readMapKey() != 'a') {
        throw const FormatException('a json tree map member is named a');
      }
    }
    // The innermost container is closed already; close the others.
    for (var i = 1; i < levels; i++) {
      final more = isMap ? r.readObjectNext() : r.readArrayNext();
      if (more == null || more) {
        return null;
      }
    }
    return NestedTree(levels, isMap: isMap);
  },
);
