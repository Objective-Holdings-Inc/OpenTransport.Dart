// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'inner.dart';

class InnerMapper extends ClassMapperBase<Inner> {
  InnerMapper._();

  static InnerMapper? _instance;
  static InnerMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = InnerMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Inner';

  static Uint8List _$blob(Inner v) => v.blob;
  static const Field<Inner, Uint8List> _f$blob = Field(
    'blob',
    _$blob,
    hook: SerializationRefused(),
  );
  static List<UuidValue> _$ids(Inner v) => v.ids;
  static const Field<Inner, List<UuidValue>> _f$ids = Field(
    'ids',
    _$ids,
    hook: SerializationRefused(),
  );
  static Map<String, List<int>?> _$labels(Inner v) => v.labels;
  static const Field<Inner, Map<String, List<int>?>> _f$labels = Field(
    'labels',
    _$labels,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Inner> fields = const {
    #blob: _f$blob,
    #ids: _f$ids,
    #labels: _f$labels,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Inner _instantiate(DecodingData data) {
    return Inner(
      blob: data.dec(_f$blob),
      ids: data.dec(_f$ids),
      labels: data.dec(_f$labels),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin InnerMappable {
  InnerCopyWith<Inner, Inner, Inner> get copyWith =>
      _InnerCopyWithImpl<Inner, Inner>(this as Inner, $identity, $identity);
  @override
  String toString() {
    return InnerMapper.ensureInitialized().stringifyValue(this as Inner);
  }

  @override
  bool operator ==(Object other) {
    return InnerMapper.ensureInitialized().equalsValue(this as Inner, other);
  }

  @override
  int get hashCode {
    return InnerMapper.ensureInitialized().hashValue(this as Inner);
  }
}

extension InnerValueCopy<$R, $Out> on ObjectCopyWith<$R, Inner, $Out> {
  InnerCopyWith<$R, Inner, $Out> get $asInner =>
      $base.as((v, t, t2) => _InnerCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class InnerCopyWith<$R, $In extends Inner, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>> get ids;
  MapCopyWith<
    $R,
    String,
    List<int>?,
    ObjectCopyWith<$R, List<int>?, List<int>?>?
  >
  get labels;
  $R call({
    Uint8List? blob,
    List<UuidValue>? ids,
    Map<String, List<int>?>? labels,
  });
  InnerCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _InnerCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Inner, $Out>
    implements InnerCopyWith<$R, Inner, $Out> {
  _InnerCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Inner> $mapper = InnerMapper.ensureInitialized();
  @override
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>>
  get ids => ListCopyWith(
    $value.ids,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(ids: v),
  );
  @override
  MapCopyWith<
    $R,
    String,
    List<int>?,
    ObjectCopyWith<$R, List<int>?, List<int>?>?
  >
  get labels => MapCopyWith(
    $value.labels,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(labels: v),
  );
  @override
  $R call({
    Uint8List? blob,
    List<UuidValue>? ids,
    Map<String, List<int>?>? labels,
  }) => $apply(
    FieldCopyWithData({
      if (blob != null) #blob: blob,
      if (ids != null) #ids: ids,
      if (labels != null) #labels: labels,
    }),
  );
  @override
  Inner $make(CopyWithData data) => Inner(
    blob: data.get(#blob, or: $value.blob),
    ids: data.get(#ids, or: $value.ids),
    labels: data.get(#labels, or: $value.labels),
  );

  @override
  InnerCopyWith<$R2, Inner, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _InnerCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

