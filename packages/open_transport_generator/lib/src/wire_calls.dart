import 'catalog_model.dart';

/// The Dart type of each scalar kind: the `dart` column of `spec/slots.json`.
const Map<String, String> dartKindTypes = {
  'int8': 'int',
  'int16': 'int',
  'int32': 'int',
  'int64': 'int',
  'int128': 'Int128',
  'uint8': 'int',
  'uint16': 'int',
  'uint32': 'int',
  'uint64': 'Uint64',
  'uint128': 'Uint128',
  'binary16': 'Float16',
  'binary32': 'Float32',
  'binary64': 'double',
  'binary128': 'Float128',
  'decimal32': 'Decimal32',
  'decimal64': 'Decimal64',
  'decimal128': 'Decimal128',
  'boolean': 'bool',
  'string': 'String',
  'bytes': 'Uint8List',
  'uuid': 'UuidValue',
  'datetime': 'OffsetDateTime',
  'date': 'LocalDate',
  'time': 'LocalTime',
  'duration': 'Duration',
  'json': 'JsonValue',
};

/// The suffix of the runtime's `read` and `write` method of a kind (`readInt32`, `writeBinary16`, `writeDateTime`).
String kindMethodSuffix(String kind) => switch (kind) {
  'boolean' => 'Boolean',
  'datetime' => 'DateTime',
  'json' => 'JsonValue',
  _ => kind[0].toUpperCase() + kind.substring(1),
};

/// The kinds whose writers return a `WireReason`; every other writer returns nothing and cannot refuse. The table
/// is checked against the runtime's own source by a test.
const Set<String> refusingWriterKinds = {
  'int8',
  'int16',
  'int32',
  'uint8',
  'uint16',
  'uint32',
  'binary16',
  'binary32',
  'binary64',
  'binary128',
  'decimal32',
  'decimal64',
  'decimal128',
  'string',
  'uuid',
  'json',
};

/// Whether the writer of [kind] returns a `WireReason`.
bool writerRefuses(String kind) => refusingWriterKinds.contains(kind);

/// The reader call of a scalar kind on a reader named [reader]: `r.readInt32()`.
String readCall(String kind, String reader) => kind == 'json'
    ? '$reader.readJsonValue()'
    : '$reader.read${kindMethodSuffix(kind)}()';

/// The writer call of a scalar kind: `w.writeInt32(v)`.
String writeCall(String kind, String writer, String value) => kind == 'json'
    ? '$writer.writeJsonValue($value)'
    : '$writer.write${kindMethodSuffix(kind)}($value)';

/// Whether a value of [type] needs a copy before it is held (a collection or `bytes`, `nullable` of one).
bool needsFreeze(TypeRef type) => switch (type) {
  ListRef() || MapRef() => true,
  KindRef(:final kind) => kind == 'bytes',
  NullableRef(:final item) => needsFreeze(item),
  _ => false,
};

/// The Dart expression that holds the value [expr] of [type] unmodifiable, all the way down: a collection is copied
/// into an unmodifiable one and `bytes` into an unmodifiable view of a copy. [dart] prints a type; [depth] names the
/// loop variable.
String freezeExpression(
  TypeRef type,
  String expr,
  String Function(TypeRef) dart, [
  int depth = 0,
]) {
  final e = 'e$depth';
  switch (type) {
    case ListRef(:final item):
      return needsFreeze(item)
          ? 'List<${dart(item)}>.unmodifiable([for (final $e in $expr) ${freezeExpression(item, e, dart, depth + 1)}])'
          : 'List<${dart(item)}>.unmodifiable($expr)';
    case MapRef(value: final item, :final uuidKey):
      final key = uuidKey ? 'UuidValue' : 'String';
      return needsFreeze(item)
          ? 'Map<$key, ${dart(item)}>.unmodifiable({for (final $e in $expr.entries) $e.key: ${freezeExpression(item, '$e.value', dart, depth + 1)}})'
          : 'Map<$key, ${dart(item)}>.unmodifiable($expr)';
    case NullableRef(:final item):
      return needsFreeze(item)
          ? 'switch ($expr) { null => null, final n$depth => ${freezeExpression(item, 'n$depth', dart, depth)} }'
          : expr;
    case KindRef(kind: 'bytes'):
      return 'Uint8List.fromList($expr).asUnmodifiableView()';
    default:
      return expr;
  }
}
