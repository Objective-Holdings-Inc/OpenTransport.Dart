// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'root.dart';

class RootMapper extends ClassMapperBase<Root> {
  RootMapper._();

  static RootMapper? _instance;
  static RootMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = RootMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Root';

  static UuidValue _$id(Root v) => v.id;
  static const Field<Root, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$kind(Root v) => v.kind;
  static const Field<Root, String> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Root> fields = const {#id: _f$id, #kind: _f$kind};

  @override
  final MappingHook hook = const SerializationRefused();
  static Root _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Root');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin RootMappable {
  RootCopyWith<Root, Root, Root> get copyWith;
}

abstract class RootCopyWith<$R, $In extends Root, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({UuidValue? id, String? kind});
  RootCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

