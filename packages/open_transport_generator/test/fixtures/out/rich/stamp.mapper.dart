// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'stamp.dart';

class StampMapper extends ClassMapperBase<Stamp> {
  StampMapper._();

  static StampMapper? _instance;
  static StampMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = StampMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Stamp';

  static UuidValue _$id(Stamp v) => v.id;
  static const Field<Stamp, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$kind(Stamp v) => v.kind;
  static const Field<Stamp, String> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Stamp> fields = const {#id: _f$id, #kind: _f$kind};

  @override
  final MappingHook hook = const SerializationRefused();
  static Stamp _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Stamp');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin StampMappable {
  StampCopyWith<Stamp, Stamp, Stamp> get copyWith;
}

abstract class StampCopyWith<$R, $In extends Stamp, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({UuidValue? id, String? kind});
  StampCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

