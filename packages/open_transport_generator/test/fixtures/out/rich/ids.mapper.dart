// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'ids.dart';

class IdsMapper extends ClassMapperBase<Ids> {
  IdsMapper._();

  static IdsMapper? _instance;
  static IdsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = IdsMapper._());
      EverythingMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Ids';

  static Map<UuidValue, Everything> _$byId(Ids v) => v.byId;
  static const Field<Ids, Map<UuidValue, Everything>> _f$byId = Field(
    'byId',
    _$byId,
    hook: SerializationRefused(),
  );
  static List<UuidValue> _$many(Ids v) => v.many;
  static const Field<Ids, List<UuidValue>> _f$many = Field(
    'many',
    _$many,
    hook: SerializationRefused(),
  );
  static List<UuidValue?> _$manyMaybe(Ids v) => v.manyMaybe;
  static const Field<Ids, List<UuidValue?>> _f$manyMaybe = Field(
    'manyMaybe',
    _$manyMaybe,
    hook: SerializationRefused(),
  );
  static UuidValue? _$maybe(Ids v) => v.maybe;
  static const Field<Ids, UuidValue> _f$maybe = Field(
    'maybe',
    _$maybe,
    hook: SerializationRefused(),
  );
  static Map<UuidValue, UuidValue> _$pairs(Ids v) => v.pairs;
  static const Field<Ids, Map<UuidValue, UuidValue>> _f$pairs = Field(
    'pairs',
    _$pairs,
    hook: SerializationRefused(),
  );
  static List<Map<UuidValue, String>> _$rows(Ids v) => v.rows;
  static const Field<Ids, List<Map<UuidValue, String>>> _f$rows = Field(
    'rows',
    _$rows,
    hook: SerializationRefused(),
  );
  static UuidValue _$single(Ids v) => v.single;
  static const Field<Ids, UuidValue> _f$single = Field(
    'single',
    _$single,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Ids> fields = const {
    #byId: _f$byId,
    #many: _f$many,
    #manyMaybe: _f$manyMaybe,
    #maybe: _f$maybe,
    #pairs: _f$pairs,
    #rows: _f$rows,
    #single: _f$single,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Ids _instantiate(DecodingData data) {
    return Ids(
      byId: data.dec(_f$byId),
      many: data.dec(_f$many),
      manyMaybe: data.dec(_f$manyMaybe),
      maybe: data.dec(_f$maybe),
      pairs: data.dec(_f$pairs),
      rows: data.dec(_f$rows),
      single: data.dec(_f$single),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin IdsMappable {
  IdsCopyWith<Ids, Ids, Ids> get copyWith =>
      _IdsCopyWithImpl<Ids, Ids>(this as Ids, $identity, $identity);
  @override
  String toString() {
    return IdsMapper.ensureInitialized().stringifyValue(this as Ids);
  }

  @override
  bool operator ==(Object other) {
    return IdsMapper.ensureInitialized().equalsValue(this as Ids, other);
  }

  @override
  int get hashCode {
    return IdsMapper.ensureInitialized().hashValue(this as Ids);
  }
}

extension IdsValueCopy<$R, $Out> on ObjectCopyWith<$R, Ids, $Out> {
  IdsCopyWith<$R, Ids, $Out> get $asIds =>
      $base.as((v, t, t2) => _IdsCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class IdsCopyWith<$R, $In extends Ids, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<
    $R,
    UuidValue,
    Everything,
    EverythingCopyWith<$R, Everything, Everything>
  >
  get byId;
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>>
  get many;
  ListCopyWith<$R, UuidValue?, ObjectCopyWith<$R, UuidValue?, UuidValue?>?>
  get manyMaybe;
  MapCopyWith<
    $R,
    UuidValue,
    UuidValue,
    ObjectCopyWith<$R, UuidValue, UuidValue>
  >
  get pairs;
  ListCopyWith<
    $R,
    Map<UuidValue, String>,
    ObjectCopyWith<$R, Map<UuidValue, String>, Map<UuidValue, String>>
  >
  get rows;
  $R call({
    Map<UuidValue, Everything>? byId,
    List<UuidValue>? many,
    List<UuidValue?>? manyMaybe,
    UuidValue? maybe,
    Map<UuidValue, UuidValue>? pairs,
    List<Map<UuidValue, String>>? rows,
    UuidValue? single,
  });
  IdsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _IdsCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Ids, $Out>
    implements IdsCopyWith<$R, Ids, $Out> {
  _IdsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Ids> $mapper = IdsMapper.ensureInitialized();
  @override
  MapCopyWith<
    $R,
    UuidValue,
    Everything,
    EverythingCopyWith<$R, Everything, Everything>
  >
  get byId => MapCopyWith(
    $value.byId,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(byId: v),
  );
  @override
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>>
  get many => ListCopyWith(
    $value.many,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(many: v),
  );
  @override
  ListCopyWith<$R, UuidValue?, ObjectCopyWith<$R, UuidValue?, UuidValue?>?>
  get manyMaybe => ListCopyWith(
    $value.manyMaybe,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(manyMaybe: v),
  );
  @override
  MapCopyWith<
    $R,
    UuidValue,
    UuidValue,
    ObjectCopyWith<$R, UuidValue, UuidValue>
  >
  get pairs => MapCopyWith(
    $value.pairs,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(pairs: v),
  );
  @override
  ListCopyWith<
    $R,
    Map<UuidValue, String>,
    ObjectCopyWith<$R, Map<UuidValue, String>, Map<UuidValue, String>>
  >
  get rows => ListCopyWith(
    $value.rows,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(rows: v),
  );
  @override
  $R call({
    Map<UuidValue, Everything>? byId,
    List<UuidValue>? many,
    List<UuidValue?>? manyMaybe,
    Object? maybe = $none,
    Map<UuidValue, UuidValue>? pairs,
    List<Map<UuidValue, String>>? rows,
    UuidValue? single,
  }) => $apply(
    FieldCopyWithData({
      if (byId != null) #byId: byId,
      if (many != null) #many: many,
      if (manyMaybe != null) #manyMaybe: manyMaybe,
      if (maybe != $none) #maybe: maybe,
      if (pairs != null) #pairs: pairs,
      if (rows != null) #rows: rows,
      if (single != null) #single: single,
    }),
  );
  @override
  Ids $make(CopyWithData data) => Ids(
    byId: data.get(#byId, or: $value.byId),
    many: data.get(#many, or: $value.many),
    manyMaybe: data.get(#manyMaybe, or: $value.manyMaybe),
    maybe: data.get(#maybe, or: $value.maybe),
    pairs: data.get(#pairs, or: $value.pairs),
    rows: data.get(#rows, or: $value.rows),
    single: data.get(#single, or: $value.single),
  );

  @override
  IdsCopyWith<$R2, Ids, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _IdsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

