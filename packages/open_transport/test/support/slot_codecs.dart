import 'package:open_transport/open_transport.dart';

import 'kind_codecs.dart';

/// The value of a nullable slot that holds null (the vector value `{"null": true}`).
final class NullValue {
  const NullValue._();

  /// The one null.
  static const NullValue instance = NullValue._();
}

/// The value `{"nested": n}` of a `list<json>` slot: n arrays, each holding the next, the innermost
/// empty.
final class NestedLists {
  /// Creates the value of [levels] nested arrays.
  const NestedLists(this.levels);

  /// The number of arrays.
  final int levels;

  @override
  bool operator ==(Object other) =>
      other is NestedLists && other.levels == levels;

  @override
  int get hashCode => levels.hashCode;
}

/// The entries of a map value in wire order.
final class MapValue {
  /// Creates a map value.
  const MapValue(this.entries);

  /// The key and value of each entry, in wire order.
  final List<(String, Object)> entries;
}

/// The codec of the slot a vector names: a scalar kind, or `list<T>`, `map<T>` or `nullable<T>` of
/// another slot, or the `list<json>` of the depth vectors. Null when this package has none.
KindCodec? slotCodec(String kind, String? slot) => _ofExpression(slot ?? kind);

KindCodec? _ofExpression(String expression) {
  if (expression == 'list<json>') {
    return _nestedLists;
  }
  final open = expression.indexOf('<');
  if (open < 0) {
    return kindCodec(expression);
  }
  final inner = _ofExpression(
    expression.substring(open + 1, expression.length - 1),
  );
  if (inner == null) {
    return null;
  }
  switch (expression.substring(0, open)) {
    case 'list':
      return _list(inner);
    case 'map':
      return _map(inner);
    case 'nullable':
      return _nullable(inner);
    default:
      return null;
  }
}

KindCodec _list(KindCodec element) => KindCodec(
  parse: (v) => [
    for (final item in v['items']! as List<Object?>)
      element.parse(item! as Map<String, Object?>),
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

KindCodec _map(KindCodec element) => KindCodec(
  parse: (v) => MapValue([
    for (final member in v['members']! as List<Object?>)
      (
        (member! as Map<String, Object?>)['name']! as String,
        element.parse(
          (member as Map<String, Object?>)['value']! as Map<String, Object?>,
        ),
      ),
  ]),
  writeMsgPack: (w, v) {
    final entries = (v as MapValue).entries;
    var reason = w.writeMapHeader(entries.length);
    for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
      reason = w.writeMapKey(entries[i].$1);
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
    final entries = <(String, Object)>[];
    for (var i = 0; i < count; i++) {
      final key = r.readMapKey();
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
      reason = w.writeMapKey(entries[i].$1);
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
    final entries = <(String, Object)>[];
    while (more != null && more) {
      final key = r.readMapKey();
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

/// `list<json>` as the depth vectors use it: arrays nested to a depth, one item per level, the
/// innermost empty.
final KindCodec _nestedLists = KindCodec(
  parse: (v) => NestedLists(v['nested']! as int),
  writeMsgPack: (w, v) {
    final levels = (v as NestedLists).levels;
    var reason = WireReason.none;
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      reason = w.writeArrayHeader(i < levels - 1 ? 1 : 0);
    }
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      w.endContainer();
    }
    return reason;
  },
  readMsgPack: (r) {
    var levels = 0;
    while (true) {
      final count = r.readArrayHeader();
      if (count == null) {
        return null;
      }
      levels++;
      if (count == 0) {
        break;
      }
    }
    for (var i = 0; i < levels; i++) {
      r.endContainer();
    }
    return NestedLists(levels);
  },
  writeJson: (w, v) {
    final levels = (v as NestedLists).levels;
    var reason = WireReason.none;
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      reason = w.writeArrayStart();
    }
    for (var i = 0; reason == WireReason.none && i < levels; i++) {
      w.writeArrayEnd();
    }
    return reason;
  },
  readJson: (r) {
    var levels = 0;
    while (true) {
      final hasItems = r.readArrayStart();
      if (hasItems == null) {
        return null;
      }
      levels++;
      if (!hasItems) {
        break;
      }
    }
    // The innermost array is closed already; close the others.
    for (var i = 1; i < levels; i++) {
      final more = r.readArrayNext();
      if (more == null || more) {
        return null;
      }
    }
    return NestedLists(levels);
  },
);
