// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'registry.dart';

class RegistryMapper extends ClassMapperBase<Registry> {
  RegistryMapper._();

  static RegistryMapper? _instance;
  static RegistryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RegistryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Registry';

  static Map<UuidValue, String> _$byId(Registry v) => v.byId;
  static const Field<Registry, Map<UuidValue, String>> _f$byId = Field(
    'byId',
    _$byId,
    hook: SerializationRefused(),
  );
  static int _$size(Registry v) => v.size;
  static const Field<Registry, int> _f$size = Field(
    'size',
    _$size,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Registry> fields = const {
    #byId: _f$byId,
    #size: _f$size,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Registry _instantiate(DecodingData data) {
    return Registry(byId: data.dec(_f$byId), size: data.dec(_f$size));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin RegistryMappable {
  RegistryCopyWith<Registry, Registry, Registry> get copyWith =>
      _RegistryCopyWithImpl<Registry, Registry>(
        this as Registry,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return RegistryMapper.ensureInitialized().stringifyValue(this as Registry);
  }

  @override
  bool operator ==(Object other) {
    return RegistryMapper.ensureInitialized().equalsValue(
      this as Registry,
      other,
    );
  }

  @override
  int get hashCode {
    return RegistryMapper.ensureInitialized().hashValue(this as Registry);
  }
}

extension RegistryValueCopy<$R, $Out> on ObjectCopyWith<$R, Registry, $Out> {
  RegistryCopyWith<$R, Registry, $Out> get $asRegistry =>
      $base.as((v, t, t2) => _RegistryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class RegistryCopyWith<$R, $In extends Registry, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<$R, UuidValue, String, ObjectCopyWith<$R, String, String>>
  get byId;
  $R call({Map<UuidValue, String>? byId, int? size});
  RegistryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _RegistryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, Registry, $Out>
    implements RegistryCopyWith<$R, Registry, $Out> {
  _RegistryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Registry> $mapper =
      RegistryMapper.ensureInitialized();
  @override
  MapCopyWith<$R, UuidValue, String, ObjectCopyWith<$R, String, String>>
  get byId => MapCopyWith(
    $value.byId,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(byId: v),
  );
  @override
  $R call({Map<UuidValue, String>? byId, int? size}) => $apply(
    FieldCopyWithData({
      if (byId != null) #byId: byId,
      if (size != null) #size: size,
    }),
  );
  @override
  Registry $make(CopyWithData data) => Registry(
    byId: data.get(#byId, or: $value.byId),
    size: data.get(#size, or: $value.size),
  );

  @override
  RegistryCopyWith<$R2, Registry, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _RegistryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

