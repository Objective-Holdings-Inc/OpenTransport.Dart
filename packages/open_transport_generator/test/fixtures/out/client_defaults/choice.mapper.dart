// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'choice.dart';

class ChoiceMapper extends ClassMapperBase<Choice> {
  ChoiceMapper._();

  static ChoiceMapper? _instance;
  static ChoiceMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ChoiceMapper._());
      PickedMapper.ensureInitialized();
      SideMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Choice';

  static bool _$flag(Choice v) => v.flag;
  static const Field<Choice, bool> _f$flag = Field(
    'flag',
    _$flag,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Choice> fields = const {#flag: _f$flag};

  @override
  final MappingHook hook = const SerializationRefused();
  static Choice _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Choice');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ChoiceMappable {
  ChoiceCopyWith<Choice, Choice, Choice> get copyWith;
}

abstract class ChoiceCopyWith<$R, $In extends Choice, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({bool? flag});
  ChoiceCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class PickedMapper extends ClassMapperBase<Picked> {
  PickedMapper._();

  static PickedMapper? _instance;
  static PickedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PickedMapper._());
      ChoiceMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Picked';

  static bool _$flag(Picked v) => v.flag;
  static const Field<Picked, bool> _f$flag = Field(
    'flag',
    _$flag,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Picked> fields = const {#flag: _f$flag};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Picked _instantiate(DecodingData data) {
    return Picked(flag: data.dec(_f$flag));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin PickedMappable {
  PickedCopyWith<Picked, Picked, Picked> get copyWith =>
      _PickedCopyWithImpl<Picked, Picked>(this as Picked, $identity, $identity);
  @override
  String toString() {
    return PickedMapper.ensureInitialized().stringifyValue(this as Picked);
  }

  @override
  bool operator ==(Object other) {
    return PickedMapper.ensureInitialized().equalsValue(this as Picked, other);
  }

  @override
  int get hashCode {
    return PickedMapper.ensureInitialized().hashValue(this as Picked);
  }
}

extension PickedValueCopy<$R, $Out> on ObjectCopyWith<$R, Picked, $Out> {
  PickedCopyWith<$R, Picked, $Out> get $asPicked =>
      $base.as((v, t, t2) => _PickedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class PickedCopyWith<$R, $In extends Picked, $Out>
    implements ChoiceCopyWith<$R, $In, $Out> {
  @override
  $R call({bool? flag});
  PickedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _PickedCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Picked, $Out>
    implements PickedCopyWith<$R, Picked, $Out> {
  _PickedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Picked> $mapper = PickedMapper.ensureInitialized();
  @override
  $R call({bool? flag}) =>
      $apply(FieldCopyWithData({if (flag != null) #flag: flag}));
  @override
  Picked $make(CopyWithData data) =>
      Picked(flag: data.get(#flag, or: $value.flag));

  @override
  PickedCopyWith<$R2, Picked, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _PickedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SideMapper extends ClassMapperBase<Side> {
  SideMapper._();

  static SideMapper? _instance;
  static SideMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SideMapper._());
      ChoiceMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Side';

  static bool _$flag(Side v) => v.flag;
  static const Field<Side, bool> _f$flag = Field(
    'flag',
    _$flag,
    hook: SerializationRefused(),
  );
  static bool _$extra(Side v) => v.extra;
  static const Field<Side, bool> _f$extra = Field(
    'extra',
    _$extra,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Side> fields = const {#flag: _f$flag, #extra: _f$extra};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Side _instantiate(DecodingData data) {
    return Side(flag: data.dec(_f$flag), extra: data.dec(_f$extra));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SideMappable {
  SideCopyWith<Side, Side, Side> get copyWith =>
      _SideCopyWithImpl<Side, Side>(this as Side, $identity, $identity);
  @override
  String toString() {
    return SideMapper.ensureInitialized().stringifyValue(this as Side);
  }

  @override
  bool operator ==(Object other) {
    return SideMapper.ensureInitialized().equalsValue(this as Side, other);
  }

  @override
  int get hashCode {
    return SideMapper.ensureInitialized().hashValue(this as Side);
  }
}

extension SideValueCopy<$R, $Out> on ObjectCopyWith<$R, Side, $Out> {
  SideCopyWith<$R, Side, $Out> get $asSide =>
      $base.as((v, t, t2) => _SideCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SideCopyWith<$R, $In extends Side, $Out>
    implements ChoiceCopyWith<$R, $In, $Out> {
  @override
  $R call({bool? flag, bool? extra});
  SideCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SideCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Side, $Out>
    implements SideCopyWith<$R, Side, $Out> {
  _SideCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Side> $mapper = SideMapper.ensureInitialized();
  @override
  $R call({bool? flag, bool? extra}) => $apply(
    FieldCopyWithData({
      if (flag != null) #flag: flag,
      if (extra != null) #extra: extra,
    }),
  );
  @override
  Side $make(CopyWithData data) => Side(
    flag: data.get(#flag, or: $value.flag),
    extra: data.get(#extra, or: $value.extra),
  );

  @override
  SideCopyWith<$R2, Side, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SideCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

