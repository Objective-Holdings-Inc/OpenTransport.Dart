// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'tick.dart';

class TickMapper extends ClassMapperBase<Tick> {
  TickMapper._();

  static TickMapper? _instance;
  static TickMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = TickMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Tick';

  static int _$count(Tick v) => v.count;
  static const Field<Tick, int> _f$count = Field(
    'count',
    _$count,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Tick> fields = const {#count: _f$count};

  @override
  final MappingHook hook = const SerializationRefused();
  static Tick _instantiate(DecodingData data) {
    return Tick(count: data.dec(_f$count));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin TickMappable {
  TickCopyWith<Tick, Tick, Tick> get copyWith =>
      _TickCopyWithImpl<Tick, Tick>(this as Tick, $identity, $identity);
  @override
  String toString() {
    return TickMapper.ensureInitialized().stringifyValue(this as Tick);
  }

  @override
  bool operator ==(Object other) {
    return TickMapper.ensureInitialized().equalsValue(this as Tick, other);
  }

  @override
  int get hashCode {
    return TickMapper.ensureInitialized().hashValue(this as Tick);
  }
}

extension TickValueCopy<$R, $Out> on ObjectCopyWith<$R, Tick, $Out> {
  TickCopyWith<$R, Tick, $Out> get $asTick =>
      $base.as((v, t, t2) => _TickCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class TickCopyWith<$R, $In extends Tick, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? count});
  TickCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _TickCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Tick, $Out>
    implements TickCopyWith<$R, Tick, $Out> {
  _TickCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Tick> $mapper = TickMapper.ensureInitialized();
  @override
  $R call({int? count}) =>
      $apply(FieldCopyWithData({if (count != null) #count: count}));
  @override
  Tick $make(CopyWithData data) =>
      Tick(count: data.get(#count, or: $value.count));

  @override
  TickCopyWith<$R2, Tick, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _TickCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

