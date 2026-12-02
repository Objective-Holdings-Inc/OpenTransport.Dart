// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'located.dart';

class LocatedMapper extends ClassMapperBase<Located> {
  LocatedMapper._();

  static LocatedMapper? _instance;
  static LocatedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = LocatedMapper._());
      StampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Located';

  static UuidValue _$id(Located v) => v.id;
  static const Field<Located, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$kind(Located v) => v.kind;
  static const Field<Located, String> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$createdAt(Located v) => v.createdAt;
  static const Field<Located, OffsetDateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Located> fields = const {
    #id: _f$id,
    #kind: _f$kind,
    #createdAt: _f$createdAt,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Located _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Located');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin LocatedMappable {
  LocatedCopyWith<Located, Located, Located> get copyWith;
}

abstract class LocatedCopyWith<$R, $In extends Located, $Out>
    implements StampCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? id, String? kind, OffsetDateTime? createdAt});
  LocatedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

