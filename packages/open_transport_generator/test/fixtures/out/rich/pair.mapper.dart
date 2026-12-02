// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'pair.dart';

class PairMapper extends ClassMapperBase<Pair> {
  PairMapper._();

  static PairMapper? _instance;
  static PairMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PairMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Pair';
  @override
  Function get typeFactory =>
      <K, V>(f) => f<Pair<K, V>>();

  static dynamic _$first(Pair v) => v.first;
  static dynamic _arg$first<K, V>(f) => f<K>();
  static const Field<Pair, dynamic> _f$first = Field(
    'first',
    _$first,
    arg: _arg$first,
    hook: SerializationRefused(),
  );
  static dynamic _$second(Pair v) => v.second;
  static dynamic _arg$second<K, V>(f) => f<V>();
  static const Field<Pair, dynamic> _f$second = Field(
    'second',
    _$second,
    arg: _arg$second,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Pair> fields = const {
    #first: _f$first,
    #second: _f$second,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Pair<K, V> _instantiate<K, V>(DecodingData data) {
    return Pair(first: data.dec(_f$first), second: data.dec(_f$second));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin PairMappable<K, V> {
  PairCopyWith<Pair<K, V>, Pair<K, V>, Pair<K, V>, K, V> get copyWith =>
      _PairCopyWithImpl<Pair<K, V>, Pair<K, V>, K, V>(
        this as Pair<K, V>,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return PairMapper.ensureInitialized().stringifyValue(this as Pair<K, V>);
  }

  @override
  bool operator ==(Object other) {
    return PairMapper.ensureInitialized().equalsValue(
      this as Pair<K, V>,
      other,
    );
  }

  @override
  int get hashCode {
    return PairMapper.ensureInitialized().hashValue(this as Pair<K, V>);
  }
}

extension PairValueCopy<$R, $Out, K, V>
    on ObjectCopyWith<$R, Pair<K, V>, $Out> {
  PairCopyWith<$R, Pair<K, V>, $Out, K, V> get $asPair =>
      $base.as((v, t, t2) => _PairCopyWithImpl<$R, $Out, K, V>(v, t, t2));
}

abstract class PairCopyWith<$R, $In extends Pair<K, V>, $Out, K, V>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({K? first, V? second});
  PairCopyWith<$R2, $In, $Out2, K, V> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _PairCopyWithImpl<$R, $Out, K, V>
    extends ClassCopyWithBase<$R, Pair<K, V>, $Out>
    implements PairCopyWith<$R, Pair<K, V>, $Out, K, V> {
  _PairCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Pair> $mapper = PairMapper.ensureInitialized();
  @override
  $R call({Object? first = $none, Object? second = $none}) => $apply(
    FieldCopyWithData({
      if (first != $none) #first: first,
      if (second != $none) #second: second,
    }),
  );
  @override
  Pair<K, V> $make(CopyWithData data) => Pair(
    first: data.get(#first, or: $value.first),
    second: data.get(#second, or: $value.second),
  );

  @override
  PairCopyWith<$R2, Pair<K, V>, $Out2, K, V> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _PairCopyWithImpl<$R2, $Out2, K, V>($value, $cast, t);
}

