// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'box.dart';

class BoxMapper extends ClassMapperBase<Box> {
  BoxMapper._();

  static BoxMapper? _instance;
  static BoxMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoxMapper._());
      PageMapper.ensureInitialized();
      InnerMapper.ensureInitialized();
      PairMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Box';

  static Page<Inner> _$inners(Box v) => v.inners;
  static const Field<Box, Page<Inner>> _f$inners = Field(
    'inners',
    _$inners,
    hook: SerializationRefused(),
  );
  static Pair<Inner, Inner?>? _$maybe(Box v) => v.maybe;
  static const Field<Box, Pair<Inner, Inner?>> _f$maybe = Field(
    'maybe',
    _$maybe,
    hook: SerializationRefused(),
  );
  static Pair<String, Inner> _$pair(Box v) => v.pair;
  static const Field<Box, Pair<String, Inner>> _f$pair = Field(
    'pair',
    _$pair,
    hook: SerializationRefused(),
  );
  static Page<int> _$plain(Box v) => v.plain;
  static const Field<Box, Page<int>> _f$plain = Field(
    'plain',
    _$plain,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Box> fields = const {
    #inners: _f$inners,
    #maybe: _f$maybe,
    #pair: _f$pair,
    #plain: _f$plain,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Box _instantiate(DecodingData data) {
    return Box(
      inners: data.dec(_f$inners),
      maybe: data.dec(_f$maybe),
      pair: data.dec(_f$pair),
      plain: data.dec(_f$plain),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoxMappable {
  BoxCopyWith<Box, Box, Box> get copyWith =>
      _BoxCopyWithImpl<Box, Box>(this as Box, $identity, $identity);
  @override
  String toString() {
    return BoxMapper.ensureInitialized().stringifyValue(this as Box);
  }

  @override
  bool operator ==(Object other) {
    return BoxMapper.ensureInitialized().equalsValue(this as Box, other);
  }

  @override
  int get hashCode {
    return BoxMapper.ensureInitialized().hashValue(this as Box);
  }
}

extension BoxValueCopy<$R, $Out> on ObjectCopyWith<$R, Box, $Out> {
  BoxCopyWith<$R, Box, $Out> get $asBox =>
      $base.as((v, t, t2) => _BoxCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoxCopyWith<$R, $In extends Box, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  PageCopyWith<$R, Page<Inner>, Page<Inner>, Inner> get inners;
  PairCopyWith<$R, Pair<Inner, Inner?>, Pair<Inner, Inner?>, Inner, Inner?>?
  get maybe;
  PairCopyWith<$R, Pair<String, Inner>, Pair<String, Inner>, String, Inner>
  get pair;
  PageCopyWith<$R, Page<int>, Page<int>, int> get plain;
  $R call({
    Page<Inner>? inners,
    Pair<Inner, Inner?>? maybe,
    Pair<String, Inner>? pair,
    Page<int>? plain,
  });
  BoxCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoxCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Box, $Out>
    implements BoxCopyWith<$R, Box, $Out> {
  _BoxCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Box> $mapper = BoxMapper.ensureInitialized();
  @override
  PageCopyWith<$R, Page<Inner>, Page<Inner>, Inner> get inners =>
      $value.inners.copyWith.$chain((v) => call(inners: v));
  @override
  PairCopyWith<$R, Pair<Inner, Inner?>, Pair<Inner, Inner?>, Inner, Inner?>?
  get maybe => $value.maybe?.copyWith.$chain((v) => call(maybe: v));
  @override
  PairCopyWith<$R, Pair<String, Inner>, Pair<String, Inner>, String, Inner>
  get pair => $value.pair.copyWith.$chain((v) => call(pair: v));
  @override
  PageCopyWith<$R, Page<int>, Page<int>, int> get plain =>
      $value.plain.copyWith.$chain((v) => call(plain: v));
  @override
  $R call({
    Page<Inner>? inners,
    Object? maybe = $none,
    Pair<String, Inner>? pair,
    Page<int>? plain,
  }) => $apply(
    FieldCopyWithData({
      if (inners != null) #inners: inners,
      if (maybe != $none) #maybe: maybe,
      if (pair != null) #pair: pair,
      if (plain != null) #plain: plain,
    }),
  );
  @override
  Box $make(CopyWithData data) => Box(
    inners: data.get(#inners, or: $value.inners),
    maybe: data.get(#maybe, or: $value.maybe),
    pair: data.get(#pair, or: $value.pair),
    plain: data.get(#plain, or: $value.plain),
  );

  @override
  BoxCopyWith<$R2, Box, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _BoxCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

