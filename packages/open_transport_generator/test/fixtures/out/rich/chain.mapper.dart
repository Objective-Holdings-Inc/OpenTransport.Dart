// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'chain.dart';

class ChainMapper extends ClassMapperBase<Chain> {
  ChainMapper._();

  static ChainMapper? _instance;
  static ChainMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ChainMapper._());
      ChainMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Chain';
  @override
  Function get typeFactory =>
      <T>(f) => f<Chain<T>>();

  static Chain<dynamic>? _$next(Chain v) => v.next;
  static dynamic _arg$next<T>(f) => f<Chain<T>>();
  static const Field<Chain, Chain<dynamic>> _f$next = Field(
    'next',
    _$next,
    arg: _arg$next,
    hook: SerializationRefused(),
  );
  static dynamic _$value(Chain v) => v.value;
  static dynamic _arg$value<T>(f) => f<T>();
  static const Field<Chain, dynamic> _f$value = Field(
    'value',
    _$value,
    arg: _arg$value,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Chain> fields = const {#next: _f$next, #value: _f$value};

  @override
  final MappingHook hook = const SerializationRefused();
  static Chain<T> _instantiate<T>(DecodingData data) {
    return Chain(next: data.dec(_f$next), value: data.dec(_f$value));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ChainMappable<T> {
  ChainCopyWith<Chain<T>, Chain<T>, Chain<T>, T> get copyWith =>
      _ChainCopyWithImpl<Chain<T>, Chain<T>, T>(
        this as Chain<T>,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ChainMapper.ensureInitialized().stringifyValue(this as Chain<T>);
  }

  @override
  bool operator ==(Object other) {
    return ChainMapper.ensureInitialized().equalsValue(this as Chain<T>, other);
  }

  @override
  int get hashCode {
    return ChainMapper.ensureInitialized().hashValue(this as Chain<T>);
  }
}

extension ChainValueCopy<$R, $Out, T> on ObjectCopyWith<$R, Chain<T>, $Out> {
  ChainCopyWith<$R, Chain<T>, $Out, T> get $asChain =>
      $base.as((v, t, t2) => _ChainCopyWithImpl<$R, $Out, T>(v, t, t2));
}

abstract class ChainCopyWith<$R, $In extends Chain<T>, $Out, T>
    implements ClassCopyWith<$R, $In, $Out> {
  ChainCopyWith<$R, Chain<T>, Chain<T>, T>? get next;
  $R call({Chain<T>? next, T? value});
  ChainCopyWith<$R2, $In, $Out2, T> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ChainCopyWithImpl<$R, $Out, T>
    extends ClassCopyWithBase<$R, Chain<T>, $Out>
    implements ChainCopyWith<$R, Chain<T>, $Out, T> {
  _ChainCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Chain> $mapper = ChainMapper.ensureInitialized();
  @override
  ChainCopyWith<$R, Chain<T>, Chain<T>, T>? get next =>
      $value.next?.copyWith.$chain((v) => call(next: v));
  @override
  $R call({Object? next = $none, Object? value = $none}) => $apply(
    FieldCopyWithData({
      if (next != $none) #next: next,
      if (value != $none) #value: value,
    }),
  );
  @override
  Chain<T> $make(CopyWithData data) => Chain(
    next: data.get(#next, or: $value.next),
    value: data.get(#value, or: $value.value),
  );

  @override
  ChainCopyWith<$R2, Chain<T>, $Out2, T> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ChainCopyWithImpl<$R2, $Out2, T>($value, $cast, t);
}

