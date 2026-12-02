// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'ordered.dart';

class OrderedMapper extends ClassMapperBase<Ordered> {
  OrderedMapper._();

  static OrderedMapper? _instance;
  static OrderedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = OrderedMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Ordered';

  static String _$beta(Ordered v) => v.beta;
  static const Field<Ordered, String> _f$beta = Field(
    'beta',
    _$beta,
    hook: SerializationRefused(),
  );
  static int _$zeta(Ordered v) => v.zeta;
  static const Field<Ordered, int> _f$zeta = Field(
    'zeta',
    _$zeta,
    hook: SerializationRefused(),
  );
  static bool _$aB(Ordered v) => v.aB;
  static const Field<Ordered, bool> _f$aB = Field(
    'aB',
    _$aB,
    hook: SerializationRefused(),
  );
  static int _$alpha(Ordered v) => v.alpha;
  static const Field<Ordered, int> _f$alpha = Field(
    'alpha',
    _$alpha,
    hook: SerializationRefused(),
  );
  static String? _$mid(Ordered v) => v.mid;
  static const Field<Ordered, String> _f$mid = Field(
    'mid',
    _$mid,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Ordered> fields = const {
    #beta: _f$beta,
    #zeta: _f$zeta,
    #aB: _f$aB,
    #alpha: _f$alpha,
    #mid: _f$mid,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Ordered _instantiate(DecodingData data) {
    return Ordered(
      beta: data.dec(_f$beta),
      zeta: data.dec(_f$zeta),
      aB: data.dec(_f$aB),
      alpha: data.dec(_f$alpha),
      mid: data.dec(_f$mid),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin OrderedMappable {
  OrderedCopyWith<Ordered, Ordered, Ordered> get copyWith =>
      _OrderedCopyWithImpl<Ordered, Ordered>(
        this as Ordered,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return OrderedMapper.ensureInitialized().stringifyValue(this as Ordered);
  }

  @override
  bool operator ==(Object other) {
    return OrderedMapper.ensureInitialized().equalsValue(
      this as Ordered,
      other,
    );
  }

  @override
  int get hashCode {
    return OrderedMapper.ensureInitialized().hashValue(this as Ordered);
  }
}

extension OrderedValueCopy<$R, $Out> on ObjectCopyWith<$R, Ordered, $Out> {
  OrderedCopyWith<$R, Ordered, $Out> get $asOrdered =>
      $base.as((v, t, t2) => _OrderedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class OrderedCopyWith<$R, $In extends Ordered, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? beta, int? zeta, bool? aB, int? alpha, String? mid});
  OrderedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _OrderedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, Ordered, $Out>
    implements OrderedCopyWith<$R, Ordered, $Out> {
  _OrderedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Ordered> $mapper =
      OrderedMapper.ensureInitialized();
  @override
  $R call({
    String? beta,
    int? zeta,
    bool? aB,
    int? alpha,
    Object? mid = $none,
  }) => $apply(
    FieldCopyWithData({
      if (beta != null) #beta: beta,
      if (zeta != null) #zeta: zeta,
      if (aB != null) #aB: aB,
      if (alpha != null) #alpha: alpha,
      if (mid != $none) #mid: mid,
    }),
  );
  @override
  Ordered $make(CopyWithData data) => Ordered(
    beta: data.get(#beta, or: $value.beta),
    zeta: data.get(#zeta, or: $value.zeta),
    aB: data.get(#aB, or: $value.aB),
    alpha: data.get(#alpha, or: $value.alpha),
    mid: data.get(#mid, or: $value.mid),
  );

  @override
  OrderedCopyWith<$R2, Ordered, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _OrderedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

