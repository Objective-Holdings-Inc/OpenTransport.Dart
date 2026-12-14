// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generated codecs of `objects.catalog.json` as the `KindCodec`s the vector runner of `open_transport` runs, so
// `objects.json` is run against generated code with the runner and the checks of the interpreter (the oracle).
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:open_transport/open_transport.dart';

import '../../../open_transport/test/support/catalog.dart';
import '../../../open_transport/test/support/kind_codecs.dart';
import '../../../open_transport/test/support/object_codecs.dart';
import '../../../open_transport/test/support/slot_codecs.dart';
import '../fixtures/out/objects/objects.dart';

/// The four generated functions of one type, erased to `Object`.
final class _Generated {
  const _Generated(
    this.writeJson,
    this.readJson,
    this.writeMsgPack,
    this.readMsgPack,
  );

  final WireReason Function(JsonWriter, Object) writeJson;
  final Object? Function(JsonReader) readJson;
  final WireReason Function(MessagePackWriter, Object) writeMsgPack;
  final Object? Function(MessagePackReader) readMsgPack;
}

_Generated _generated<T extends Object>(
  WireReason Function(JsonWriter, T) writeJson,
  T? Function(JsonReader) readJson,
  WireReason Function(MessagePackWriter, T) writeMessagePack,
  T? Function(MessagePackReader) readMessagePack,
) => _Generated(
  (w, v) => writeJson(w, v as T),
  readJson,
  (w, v) => writeMessagePack(w, v as T),
  readMessagePack,
);

/// The generated type of each slot name that `objects.json` uses.
final Map<String, _Generated> _named = {
  // An extension type is not an `Object`: flags travel as the `int` they are at run time (a `uint64` as its bit pattern).
  'Access': _Generated(
    (w, v) => AccessCodec.writeJson(w, v as Access),
    (r) => AccessCodec.readJson(r) as int?,
    (w, v) => AccessCodec.writeMessagePack(w, v as Access),
    (r) => AccessCodec.readMessagePack(r) as int?,
  ),
  'Color': _generated(
    ColorCodec.writeJson,
    ColorCodec.readJson,
    ColorCodec.writeMessagePack,
    ColorCodec.readMessagePack,
  ),
  'Empty': _generated(
    EmptyCodec.writeJson,
    EmptyCodec.readJson,
    EmptyCodec.writeMessagePack,
    EmptyCodec.readMessagePack,
  ),
  'Flat5': _generated(
    Flat5Codec.writeJson,
    Flat5Codec.readJson,
    Flat5Codec.writeMessagePack,
    Flat5Codec.readMessagePack,
  ),
  'Holder': _generated(
    HolderCodec.writeJson,
    HolderCodec.readJson,
    HolderCodec.writeMessagePack,
    HolderCodec.readMessagePack,
  ),
  'Leaf': _generated(
    LeafCodec.writeJson,
    LeafCodec.readJson,
    LeafCodec.writeMessagePack,
    LeafCodec.readMessagePack,
  ),
  'Level': _generated(
    LevelCodec.writeJson,
    LevelCodec.readJson,
    LevelCodec.writeMessagePack,
    LevelCodec.readMessagePack,
  ),
  'Mask64': _Generated(
    (w, v) => Mask64Codec.writeJson(w, v as Mask64),
    (r) => Mask64Codec.readJson(r) as int?,
    (w, v) => Mask64Codec.writeMessagePack(w, v as Mask64),
    (r) => Mask64Codec.readMessagePack(r) as int?,
  ),
  'Mask8': _Generated(
    (w, v) => Mask8Codec.writeJson(w, v as Mask8),
    (r) => Mask8Codec.readJson(r) as int?,
    (w, v) => Mask8Codec.writeMessagePack(w, v as Mask8),
    (r) => Mask8Codec.readMessagePack(r) as int?,
  ),
  'Ordered': _generated(
    OrderedCodec.writeJson,
    OrderedCodec.readJson,
    OrderedCodec.writeMessagePack,
    OrderedCodec.readMessagePack,
  ),
  'Pair2': _generated(
    Pair2Codec.writeJson,
    Pair2Codec.readJson,
    Pair2Codec.writeMessagePack,
    Pair2Codec.readMessagePack,
  ),
  'Permission': _Generated(
    (w, v) => PermissionCodec.writeJson(w, v as Permission),
    (r) => PermissionCodec.readJson(r) as int?,
    (w, v) => PermissionCodec.writeMessagePack(w, v as Permission),
    (r) => PermissionCodec.readMessagePack(r) as int?,
  ),
  'Registry': _generated(
    RegistryCodec.writeJson,
    RegistryCodec.readJson,
    RegistryCodec.writeMessagePack,
    RegistryCodec.readMessagePack,
  ),
  'Shape': _generated(
    ShapeCodec.writeJson,
    ShapeCodec.readJson,
    ShapeCodec.writeMessagePack,
    ShapeCodec.readMessagePack,
  ),
  'Wide15': _generated(
    Wide15Codec.writeJson,
    Wide15Codec.readJson,
    Wide15Codec.writeMessagePack,
    Wide15Codec.readMessagePack,
  ),
  'Wide16': _generated(
    Wide16Codec.writeJson,
    Wide16Codec.readJson,
    Wide16Codec.writeMessagePack,
    Wide16Codec.readMessagePack,
  ),
  'Page<int32>': _generated(
    PageOfInt32Codec.writeJson,
    PageOfInt32Codec.readJson,
    PageOfInt32Codec.writeMessagePack,
    PageOfInt32Codec.readMessagePack,
  ),
  'Page<string>': _generated(
    PageOfStringCodec.writeJson,
    PageOfStringCodec.readJson,
    PageOfStringCodec.writeMessagePack,
    PageOfStringCodec.readMessagePack,
  ),
  'Page<Flat5>': _generated(
    PageOfFlat5Codec.writeJson,
    PageOfFlat5Codec.readJson,
    PageOfFlat5Codec.writeMessagePack,
    PageOfFlat5Codec.readMessagePack,
  ),
};

/// The slot names that are generated types.
Set<String> get generatedSlotNames => _named.keys.toSet();

/// How a slot of a vector reaches the generated code: [direct] a generated type is the slot, [wrapped] a hand-written
/// list, map or nullable of the test support holds generated types, [primitive] the slot is built of the runtime's own
/// codecs only (a `json` tree, `nullable<int32>`).
enum SlotPath { direct, wrapped, primitive }

/// The [SlotPath] of the slot text [slot] (null for a plain kind).
SlotPath slotPath(String? slot) {
  if (slot == null) {
    return SlotPath.primitive;
  }
  if (_named.containsKey(slot)) {
    return SlotPath.direct;
  }
  return RegExp(r'[A-Z][A-Za-z0-9]*')
          .allMatches(slot)
          .any((m) => _named.keys.any((k) => k.startsWith(m.group(0)!)))
      ? SlotPath.wrapped
      : SlotPath.primitive;
}

/// The slots (by text) whose value could not be built because the generated type cannot hold it: an undeclared
/// enum value, a null in a non-nullable member. The interpreter refuses them on write; the type system refuses them
/// here. Filled while the codecs parse vector values.
final List<String> unrepresentable = [];

bool _same(Object a, Object b) => const DeepCollectionEquality().equals(a, b);

/// The slot codec of [expr] over the generated codecs, or null when a part of it has none. [oracle] is the
/// interpreter's catalog, used only to turn a vector's language-neutral value into bytes that the generated reader
/// reads into a typed value.
KindCodec? generatedCodecOf(TypeExpr expr, Catalog oracle) {
  final args = expr.args;
  if (expr.name == 'json' && args.isEmpty) {
    return jsonTreeCodec();
  }
  switch (expr.name) {
    case 'list' when args.length == 1:
      final element = generatedCodecOf(args.single, oracle);
      return element == null ? null : _list(element);
    case 'nullable' when args.length == 1:
      final element = generatedCodecOf(args.single, oracle);
      return element == null ? null : _nullable(element);
    case 'map' when args.length == 1:
      final element = generatedCodecOf(args.single, oracle);
      return element == null ? null : _map(element);
  }
  final generated = _named[expr.toString()];
  if (generated != null) {
    return _typed(expr, generated, oracle);
  }
  return args.isEmpty ? kindCodec(expr.name) : null;
}

/// A generated type: the value of a vector is built by writing it with the interpreter and reading the bytes with the
/// generated reader, so the typed value comes from the generated side and the bytes from an independent one.
KindCodec _typed(TypeExpr expr, _Generated g, Catalog oracle) {
  final interpreter = codecOf(expr, oracle)!;
  return KindCodec(
    parse: (v) {
      final value = interpreter.parse(v);
      final written = interpreter.toMsgPack(value);
      if (written.bytes == null) {
        unrepresentable.add('$expr: ${written.reason.code}');
        throw WireException(
          written.reason,
          'the generated type cannot hold this value',
        );
      }
      final reader = MessagePackReader(written.bytes!);
      final typed = g.readMsgPack(reader);
      if (typed == null || reader.finish() != WireReason.none) {
        throw StateError(
          'the generated reader did not read the interpreter\'s bytes of $expr: ${reader.reason.code}',
        );
      }
      return typed;
    },
    writeMsgPack: g.writeMsgPack,
    readMsgPack: g.readMsgPack,
    writeJson: g.writeJson,
    readJson: g.readJson,
    same: _same,
  );
}

/// The value `{"nested": n}` of a list slot: n lists, one item per level, the leaf in the innermost.
List<Map<String, Object?>> _items(Map<String, Object?> v) {
  if (!v.containsKey('nested')) {
    return (v['items']! as List<Object?>).cast<Map<String, Object?>>();
  }
  final levels = v['nested']! as int;
  final leaf = v['leaf'] as Map<String, Object?>?;
  return levels == 1
      ? [?leaf]
      : [
          {...v, 'nested': levels - 1},
        ];
}

KindCodec _list(KindCodec element) => KindCodec(
  parse: (v) => [for (final item in _items(v)) element.parse(item)],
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
  same: _same,
);

KindCodec _map(KindCodec element) => KindCodec(
  parse: (v) => {
    for (final member
        in (v['members']! as List<Object?>).cast<Map<String, Object?>>())
      member['name']! as String: element.parse(
        member['value']! as Map<String, Object?>,
      ),
  },
  writeMsgPack: (w, v) {
    final entries = (v as Map<String, Object>).entries.toList();
    var reason = w.writeMapHeader(entries.length);
    for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
      reason = w.writeMapKey(entries[i].key);
      if (reason == WireReason.none) {
        reason = element.writeMsgPack(w, entries[i].value);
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
    final items = <String, Object>{};
    for (var i = 0; i < count; i++) {
      final key = r.readMapKey();
      final value = key == null ? null : element.readMsgPack(r);
      if (value == null) {
        return null;
      }
      items[key!] = value;
    }
    r.endContainer();
    return items;
  },
  writeJson: (w, v) {
    final entries = (v as Map<String, Object>).entries.toList();
    var reason = w.writeObjectStart();
    for (var i = 0; reason == WireReason.none && i < entries.length; i++) {
      reason = w.writeMapKey(entries[i].key);
      if (reason == WireReason.none) {
        reason = element.writeJson(w, entries[i].value);
      }
    }
    if (reason == WireReason.none) {
      w.writeObjectEnd();
    }
    return reason;
  },
  readJson: (r) {
    var more = r.readObjectStart();
    final items = <String, Object>{};
    while (more != null && more) {
      final key = r.readMapKey();
      final value = key == null ? null : element.readJson(r);
      if (value == null) {
        return null;
      }
      items[key!] = value;
      more = r.readObjectNext();
    }
    return more == null ? null : items;
  },
  same: _same,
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

/// The bytes the codec writes, ignoring the reason: used to compare two codecs.
Uint8List? writtenBytes(KindCodec codec, Object value, {required bool json}) {
  final out = json ? codec.toJson(value) : codec.toMsgPack(value);
  return out.bytes;
}
