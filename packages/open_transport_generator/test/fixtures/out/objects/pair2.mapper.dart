// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'pair2.dart';

class Pair2Mapper extends ClassMapperBase<Pair2> {
  Pair2Mapper._();

  static Pair2Mapper? _instance;
  static Pair2Mapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = Pair2Mapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Pair2';

  static String _$first(Pair2 v) => v.first;
  static const Field<Pair2, String> _f$first = Field(
    'first',
    _$first,
    hook: SerializationRefused(),
  );
  static String _$second(Pair2 v) => v.second;
  static const Field<Pair2, String> _f$second = Field(
    'second',
    _$second,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Pair2> fields = const {
    #first: _f$first,
    #second: _f$second,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Pair2 _instantiate(DecodingData data) {
    return Pair2(first: data.dec(_f$first), second: data.dec(_f$second));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin Pair2Mappable {
  Pair2CopyWith<Pair2, Pair2, Pair2> get copyWith =>
      _Pair2CopyWithImpl<Pair2, Pair2>(this as Pair2, $identity, $identity);
  @override
  String toString() {
    return Pair2Mapper.ensureInitialized().stringifyValue(this as Pair2);
  }

  @override
  bool operator ==(Object other) {
    return Pair2Mapper.ensureInitialized().equalsValue(this as Pair2, other);
  }

  @override
  int get hashCode {
    return Pair2Mapper.ensureInitialized().hashValue(this as Pair2);
  }
}

extension Pair2ValueCopy<$R, $Out> on ObjectCopyWith<$R, Pair2, $Out> {
  Pair2CopyWith<$R, Pair2, $Out> get $asPair2 =>
      $base.as((v, t, t2) => _Pair2CopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class Pair2CopyWith<$R, $In extends Pair2, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? first, String? second});
  Pair2CopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _Pair2CopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Pair2, $Out>
    implements Pair2CopyWith<$R, Pair2, $Out> {
  _Pair2CopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Pair2> $mapper = Pair2Mapper.ensureInitialized();
  @override
  $R call({String? first, String? second}) => $apply(
    FieldCopyWithData({
      if (first != null) #first: first,
      if (second != null) #second: second,
    }),
  );
  @override
  Pair2 $make(CopyWithData data) => Pair2(
    first: data.get(#first, or: $value.first),
    second: data.get(#second, or: $value.second),
  );

  @override
  Pair2CopyWith<$R2, Pair2, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _Pair2CopyWithImpl<$R2, $Out2>($value, $cast, t);
}

