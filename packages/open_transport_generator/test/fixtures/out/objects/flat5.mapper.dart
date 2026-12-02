// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'flat5.dart';

class Flat5Mapper extends ClassMapperBase<Flat5> {
  Flat5Mapper._();

  static Flat5Mapper? _instance;
  static Flat5Mapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = Flat5Mapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Flat5';

  static int _$alpha(Flat5 v) => v.alpha;
  static const Field<Flat5, int> _f$alpha = Field(
    'alpha',
    _$alpha,
    hook: SerializationRefused(),
  );
  static String? _$beta(Flat5 v) => v.beta;
  static const Field<Flat5, String> _f$beta = Field(
    'beta',
    _$beta,
    hook: SerializationRefused(),
  );
  static Float16 _$delta(Flat5 v) => v.delta;
  static const Field<Flat5, Float16> _f$delta = Field(
    'delta',
    _$delta,
    hook: SerializationRefused(),
  );
  static int? _$epsilon(Flat5 v) => v.epsilon;
  static const Field<Flat5, int> _f$epsilon = Field(
    'epsilon',
    _$epsilon,
    hook: SerializationRefused(),
  );
  static String _$gamma(Flat5 v) => v.gamma;
  static const Field<Flat5, String> _f$gamma = Field(
    'gamma',
    _$gamma,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Flat5> fields = const {
    #alpha: _f$alpha,
    #beta: _f$beta,
    #delta: _f$delta,
    #epsilon: _f$epsilon,
    #gamma: _f$gamma,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Flat5 _instantiate(DecodingData data) {
    return Flat5(
      alpha: data.dec(_f$alpha),
      beta: data.dec(_f$beta),
      delta: data.dec(_f$delta),
      epsilon: data.dec(_f$epsilon),
      gamma: data.dec(_f$gamma),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin Flat5Mappable {
  Flat5CopyWith<Flat5, Flat5, Flat5> get copyWith =>
      _Flat5CopyWithImpl<Flat5, Flat5>(this as Flat5, $identity, $identity);
  @override
  String toString() {
    return Flat5Mapper.ensureInitialized().stringifyValue(this as Flat5);
  }

  @override
  bool operator ==(Object other) {
    return Flat5Mapper.ensureInitialized().equalsValue(this as Flat5, other);
  }

  @override
  int get hashCode {
    return Flat5Mapper.ensureInitialized().hashValue(this as Flat5);
  }
}

extension Flat5ValueCopy<$R, $Out> on ObjectCopyWith<$R, Flat5, $Out> {
  Flat5CopyWith<$R, Flat5, $Out> get $asFlat5 =>
      $base.as((v, t, t2) => _Flat5CopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class Flat5CopyWith<$R, $In extends Flat5, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    int? alpha,
    String? beta,
    Float16? delta,
    int? epsilon,
    String? gamma,
  });
  Flat5CopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _Flat5CopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Flat5, $Out>
    implements Flat5CopyWith<$R, Flat5, $Out> {
  _Flat5CopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Flat5> $mapper = Flat5Mapper.ensureInitialized();
  @override
  $R call({
    int? alpha,
    Object? beta = $none,
    Float16? delta,
    Object? epsilon = $none,
    String? gamma,
  }) => $apply(
    FieldCopyWithData({
      if (alpha != null) #alpha: alpha,
      if (beta != $none) #beta: beta,
      if (delta != null) #delta: delta,
      if (epsilon != $none) #epsilon: epsilon,
      if (gamma != null) #gamma: gamma,
    }),
  );
  @override
  Flat5 $make(CopyWithData data) => Flat5(
    alpha: data.get(#alpha, or: $value.alpha),
    beta: data.get(#beta, or: $value.beta),
    delta: data.get(#delta, or: $value.delta),
    epsilon: data.get(#epsilon, or: $value.epsilon),
    gamma: data.get(#gamma, or: $value.gamma),
  );

  @override
  Flat5CopyWith<$R2, Flat5, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _Flat5CopyWithImpl<$R2, $Out2>($value, $cast, t);
}

