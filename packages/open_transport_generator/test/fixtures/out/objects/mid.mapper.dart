// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'mid.dart';

class MidMapper extends ClassMapperBase<Mid> {
  MidMapper._();

  static MidMapper? _instance;
  static MidMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MidMapper._());
      RootMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Mid';

  static UuidValue _$id(Mid v) => v.id;
  static const Field<Mid, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$kind(Mid v) => v.kind;
  static const Field<Mid, String> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$createdAt(Mid v) => v.createdAt;
  static const Field<Mid, OffsetDateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Mid> fields = const {
    #id: _f$id,
    #kind: _f$kind,
    #createdAt: _f$createdAt,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Mid _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Mid');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin MidMappable {
  MidCopyWith<Mid, Mid, Mid> get copyWith;
}

abstract class MidCopyWith<$R, $In extends Mid, $Out>
    implements RootCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? id, String? kind, OffsetDateTime? createdAt});
  MidCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

