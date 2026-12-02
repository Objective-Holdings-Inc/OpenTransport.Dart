// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'containers.dart';

class ContainersMapper extends ClassMapperBase<Containers> {
  ContainersMapper._();

  static ContainersMapper? _instance;
  static ContainersMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ContainersMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Containers';

  static Map<String, Uint8List> _$blobs(Containers v) => v.blobs;
  static const Field<Containers, Map<String, Uint8List>> _f$blobs = Field(
    'blobs',
    _$blobs,
    hook: SerializationRefused(),
  );
  static List<List<int>> _$grid(Containers v) => v.grid;
  static const Field<Containers, List<List<int>>> _f$grid = Field(
    'grid',
    _$grid,
    hook: SerializationRefused(),
  );
  static List<int?> _$items(Containers v) => v.items;
  static const Field<Containers, List<int?>> _f$items = Field(
    'items',
    _$items,
    hook: SerializationRefused(),
  );
  static Map<String, String> _$labels(Containers v) => v.labels;
  static const Field<Containers, Map<String, String>> _f$labels = Field(
    'labels',
    _$labels,
    hook: SerializationRefused(),
  );
  static Map<String, String>? _$maybeLabels(Containers v) => v.maybeLabels;
  static const Field<Containers, Map<String, String>> _f$maybeLabels = Field(
    'maybeLabels',
    _$maybeLabels,
    hook: SerializationRefused(),
  );
  static List<String>? _$maybeNames(Containers v) => v.maybeNames;
  static const Field<Containers, List<String>> _f$maybeNames = Field(
    'maybeNames',
    _$maybeNames,
    hook: SerializationRefused(),
  );
  static List<String> _$names(Containers v) => v.names;
  static const Field<Containers, List<String>> _f$names = Field(
    'names',
    _$names,
    hook: SerializationRefused(),
  );
  static Map<String, Map<String, int>> _$nested(Containers v) => v.nested;
  static const Field<Containers, Map<String, Map<String, int>>> _f$nested =
      Field('nested', _$nested, hook: SerializationRefused());
  static Map<UuidValue, String> _$owners(Containers v) => v.owners;
  static const Field<Containers, Map<UuidValue, String>> _f$owners = Field(
    'owners',
    _$owners,
    hook: SerializationRefused(),
  );
  static Map<String, JsonValue> _$payload(Containers v) => v.payload;
  static const Field<Containers, Map<String, JsonValue>> _f$payload = Field(
    'payload',
    _$payload,
    hook: SerializationRefused(),
  );
  static Map<UuidValue, List<UuidValue>> _$tagsById(Containers v) => v.tagsById;
  static const Field<Containers, Map<UuidValue, List<UuidValue>>> _f$tagsById =
      Field('tagsById', _$tagsById, hook: SerializationRefused());

  @override
  final MappableFields<Containers> fields = const {
    #blobs: _f$blobs,
    #grid: _f$grid,
    #items: _f$items,
    #labels: _f$labels,
    #maybeLabels: _f$maybeLabels,
    #maybeNames: _f$maybeNames,
    #names: _f$names,
    #nested: _f$nested,
    #owners: _f$owners,
    #payload: _f$payload,
    #tagsById: _f$tagsById,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Containers _instantiate(DecodingData data) {
    return Containers(
      blobs: data.dec(_f$blobs),
      grid: data.dec(_f$grid),
      items: data.dec(_f$items),
      labels: data.dec(_f$labels),
      maybeLabels: data.dec(_f$maybeLabels),
      maybeNames: data.dec(_f$maybeNames),
      names: data.dec(_f$names),
      nested: data.dec(_f$nested),
      owners: data.dec(_f$owners),
      payload: data.dec(_f$payload),
      tagsById: data.dec(_f$tagsById),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ContainersMappable {
  ContainersCopyWith<Containers, Containers, Containers> get copyWith =>
      _ContainersCopyWithImpl<Containers, Containers>(
        this as Containers,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ContainersMapper.ensureInitialized().stringifyValue(
      this as Containers,
    );
  }

  @override
  bool operator ==(Object other) {
    return ContainersMapper.ensureInitialized().equalsValue(
      this as Containers,
      other,
    );
  }

  @override
  int get hashCode {
    return ContainersMapper.ensureInitialized().hashValue(this as Containers);
  }
}

extension ContainersValueCopy<$R, $Out>
    on ObjectCopyWith<$R, Containers, $Out> {
  ContainersCopyWith<$R, Containers, $Out> get $asContainers =>
      $base.as((v, t, t2) => _ContainersCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ContainersCopyWith<$R, $In extends Containers, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<$R, String, Uint8List, ObjectCopyWith<$R, Uint8List, Uint8List>>
  get blobs;
  ListCopyWith<$R, List<int>, ObjectCopyWith<$R, List<int>, List<int>>>
  get grid;
  ListCopyWith<$R, int?, ObjectCopyWith<$R, int?, int?>?> get items;
  MapCopyWith<$R, String, String, ObjectCopyWith<$R, String, String>>
  get labels;
  MapCopyWith<$R, String, String, ObjectCopyWith<$R, String, String>>?
  get maybeLabels;
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>? get maybeNames;
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get names;
  MapCopyWith<
    $R,
    String,
    Map<String, int>,
    ObjectCopyWith<$R, Map<String, int>, Map<String, int>>
  >
  get nested;
  MapCopyWith<$R, UuidValue, String, ObjectCopyWith<$R, String, String>>
  get owners;
  MapCopyWith<$R, String, JsonValue, ObjectCopyWith<$R, JsonValue, JsonValue>>
  get payload;
  MapCopyWith<
    $R,
    UuidValue,
    List<UuidValue>,
    ObjectCopyWith<$R, List<UuidValue>, List<UuidValue>>
  >
  get tagsById;
  $R call({
    Map<String, Uint8List>? blobs,
    List<List<int>>? grid,
    List<int?>? items,
    Map<String, String>? labels,
    Map<String, String>? maybeLabels,
    List<String>? maybeNames,
    List<String>? names,
    Map<String, Map<String, int>>? nested,
    Map<UuidValue, String>? owners,
    Map<String, JsonValue>? payload,
    Map<UuidValue, List<UuidValue>>? tagsById,
  });
  ContainersCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ContainersCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, Containers, $Out>
    implements ContainersCopyWith<$R, Containers, $Out> {
  _ContainersCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Containers> $mapper =
      ContainersMapper.ensureInitialized();
  @override
  MapCopyWith<$R, String, Uint8List, ObjectCopyWith<$R, Uint8List, Uint8List>>
  get blobs => MapCopyWith(
    $value.blobs,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(blobs: v),
  );
  @override
  ListCopyWith<$R, List<int>, ObjectCopyWith<$R, List<int>, List<int>>>
  get grid => ListCopyWith(
    $value.grid,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(grid: v),
  );
  @override
  ListCopyWith<$R, int?, ObjectCopyWith<$R, int?, int?>?> get items =>
      ListCopyWith(
        $value.items,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(items: v),
      );
  @override
  MapCopyWith<$R, String, String, ObjectCopyWith<$R, String, String>>
  get labels => MapCopyWith(
    $value.labels,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(labels: v),
  );
  @override
  MapCopyWith<$R, String, String, ObjectCopyWith<$R, String, String>>?
  get maybeLabels => $value.maybeLabels != null
      ? MapCopyWith(
          $value.maybeLabels!,
          (v, t) => ObjectCopyWith(v, $identity, t),
          (v) => call(maybeLabels: v),
        )
      : null;
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>?
  get maybeNames => $value.maybeNames != null
      ? ListCopyWith(
          $value.maybeNames!,
          (v, t) => ObjectCopyWith(v, $identity, t),
          (v) => call(maybeNames: v),
        )
      : null;
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get names =>
      ListCopyWith(
        $value.names,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(names: v),
      );
  @override
  MapCopyWith<
    $R,
    String,
    Map<String, int>,
    ObjectCopyWith<$R, Map<String, int>, Map<String, int>>
  >
  get nested => MapCopyWith(
    $value.nested,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(nested: v),
  );
  @override
  MapCopyWith<$R, UuidValue, String, ObjectCopyWith<$R, String, String>>
  get owners => MapCopyWith(
    $value.owners,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(owners: v),
  );
  @override
  MapCopyWith<$R, String, JsonValue, ObjectCopyWith<$R, JsonValue, JsonValue>>
  get payload => MapCopyWith(
    $value.payload,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(payload: v),
  );
  @override
  MapCopyWith<
    $R,
    UuidValue,
    List<UuidValue>,
    ObjectCopyWith<$R, List<UuidValue>, List<UuidValue>>
  >
  get tagsById => MapCopyWith(
    $value.tagsById,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(tagsById: v),
  );
  @override
  $R call({
    Map<String, Uint8List>? blobs,
    List<List<int>>? grid,
    List<int?>? items,
    Map<String, String>? labels,
    Object? maybeLabels = $none,
    Object? maybeNames = $none,
    List<String>? names,
    Map<String, Map<String, int>>? nested,
    Map<UuidValue, String>? owners,
    Map<String, JsonValue>? payload,
    Map<UuidValue, List<UuidValue>>? tagsById,
  }) => $apply(
    FieldCopyWithData({
      if (blobs != null) #blobs: blobs,
      if (grid != null) #grid: grid,
      if (items != null) #items: items,
      if (labels != null) #labels: labels,
      if (maybeLabels != $none) #maybeLabels: maybeLabels,
      if (maybeNames != $none) #maybeNames: maybeNames,
      if (names != null) #names: names,
      if (nested != null) #nested: nested,
      if (owners != null) #owners: owners,
      if (payload != null) #payload: payload,
      if (tagsById != null) #tagsById: tagsById,
    }),
  );
  @override
  Containers $make(CopyWithData data) => Containers(
    blobs: data.get(#blobs, or: $value.blobs),
    grid: data.get(#grid, or: $value.grid),
    items: data.get(#items, or: $value.items),
    labels: data.get(#labels, or: $value.labels),
    maybeLabels: data.get(#maybeLabels, or: $value.maybeLabels),
    maybeNames: data.get(#maybeNames, or: $value.maybeNames),
    names: data.get(#names, or: $value.names),
    nested: data.get(#nested, or: $value.nested),
    owners: data.get(#owners, or: $value.owners),
    payload: data.get(#payload, or: $value.payload),
    tagsById: data.get(#tagsById, or: $value.tagsById),
  );

  @override
  ContainersCopyWith<$R2, Containers, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ContainersCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

