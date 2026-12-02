// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'id_list.dart';

class IdListMapper extends ClassMapperBase<IdList> {
  IdListMapper._();

  static IdListMapper? _instance;
  static IdListMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = IdListMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'IdList';

  static List<UuidValue> _$ids(IdList v) => v.ids;
  static const Field<IdList, List<UuidValue>> _f$ids = Field(
    'ids',
    _$ids,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<IdList> fields = const {#ids: _f$ids};

  @override
  final MappingHook hook = const SerializationRefused();
  static IdList _instantiate(DecodingData data) {
    return IdList(ids: data.dec(_f$ids));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin IdListMappable {
  IdListCopyWith<IdList, IdList, IdList> get copyWith =>
      _IdListCopyWithImpl<IdList, IdList>(this as IdList, $identity, $identity);
  @override
  String toString() {
    return IdListMapper.ensureInitialized().stringifyValue(this as IdList);
  }

  @override
  bool operator ==(Object other) {
    return IdListMapper.ensureInitialized().equalsValue(this as IdList, other);
  }

  @override
  int get hashCode {
    return IdListMapper.ensureInitialized().hashValue(this as IdList);
  }
}

extension IdListValueCopy<$R, $Out> on ObjectCopyWith<$R, IdList, $Out> {
  IdListCopyWith<$R, IdList, $Out> get $asIdList =>
      $base.as((v, t, t2) => _IdListCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class IdListCopyWith<$R, $In extends IdList, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>> get ids;
  $R call({List<UuidValue>? ids});
  IdListCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _IdListCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, IdList, $Out>
    implements IdListCopyWith<$R, IdList, $Out> {
  _IdListCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<IdList> $mapper = IdListMapper.ensureInitialized();
  @override
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>>
  get ids => ListCopyWith(
    $value.ids,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(ids: v),
  );
  @override
  $R call({List<UuidValue>? ids}) =>
      $apply(FieldCopyWithData({if (ids != null) #ids: ids}));
  @override
  IdList $make(CopyWithData data) =>
      IdList(ids: data.get(#ids, or: $value.ids));

  @override
  IdListCopyWith<$R2, IdList, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _IdListCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

