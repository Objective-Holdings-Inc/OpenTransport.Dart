// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'zoo.dart';

class ZooMapper extends ClassMapperBase<Zoo> {
  ZooMapper._();

  static ZooMapper? _instance;
  static ZooMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ZooMapper._());
      AnimalMapper.ensureInitialized();
      DogMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Zoo';

  static List<Animal> _$all(Zoo v) => v.all;
  static const Field<Zoo, List<Animal>> _f$all = Field(
    'all',
    _$all,
    hook: SerializationRefused(),
  );
  static Animal? _$maybe(Zoo v) => v.maybe;
  static const Field<Zoo, Animal> _f$maybe = Field(
    'maybe',
    _$maybe,
    hook: SerializationRefused(),
  );
  static Dog _$star(Zoo v) => v.star;
  static const Field<Zoo, Dog> _f$star = Field(
    'star',
    _$star,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Zoo> fields = const {
    #all: _f$all,
    #maybe: _f$maybe,
    #star: _f$star,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Zoo _instantiate(DecodingData data) {
    return Zoo(
      all: data.dec(_f$all),
      maybe: data.dec(_f$maybe),
      star: data.dec(_f$star),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ZooMappable {
  ZooCopyWith<Zoo, Zoo, Zoo> get copyWith =>
      _ZooCopyWithImpl<Zoo, Zoo>(this as Zoo, $identity, $identity);
  @override
  String toString() {
    return ZooMapper.ensureInitialized().stringifyValue(this as Zoo);
  }

  @override
  bool operator ==(Object other) {
    return ZooMapper.ensureInitialized().equalsValue(this as Zoo, other);
  }

  @override
  int get hashCode {
    return ZooMapper.ensureInitialized().hashValue(this as Zoo);
  }
}

extension ZooValueCopy<$R, $Out> on ObjectCopyWith<$R, Zoo, $Out> {
  ZooCopyWith<$R, Zoo, $Out> get $asZoo =>
      $base.as((v, t, t2) => _ZooCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ZooCopyWith<$R, $In extends Zoo, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, Animal, AnimalCopyWith<$R, Animal, Animal>> get all;
  AnimalCopyWith<$R, Animal, Animal>? get maybe;
  DogCopyWith<$R, Dog, Dog> get star;
  $R call({List<Animal>? all, Animal? maybe, Dog? star});
  ZooCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ZooCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Zoo, $Out>
    implements ZooCopyWith<$R, Zoo, $Out> {
  _ZooCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Zoo> $mapper = ZooMapper.ensureInitialized();
  @override
  ListCopyWith<$R, Animal, AnimalCopyWith<$R, Animal, Animal>> get all =>
      ListCopyWith(
        $value.all,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(all: v),
      );
  @override
  AnimalCopyWith<$R, Animal, Animal>? get maybe =>
      $value.maybe?.copyWith.$chain((v) => call(maybe: v));
  @override
  DogCopyWith<$R, Dog, Dog> get star =>
      $value.star.copyWith.$chain((v) => call(star: v));
  @override
  $R call({List<Animal>? all, Object? maybe = $none, Dog? star}) => $apply(
    FieldCopyWithData({
      if (all != null) #all: all,
      if (maybe != $none) #maybe: maybe,
      if (star != null) #star: star,
    }),
  );
  @override
  Zoo $make(CopyWithData data) => Zoo(
    all: data.get(#all, or: $value.all),
    maybe: data.get(#maybe, or: $value.maybe),
    star: data.get(#star, or: $value.star),
  );

  @override
  ZooCopyWith<$R2, Zoo, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _ZooCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

