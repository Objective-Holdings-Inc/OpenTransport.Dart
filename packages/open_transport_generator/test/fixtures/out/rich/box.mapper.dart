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
      SampleMapper.ensureInitialized();
      IdListMapper.ensureInitialized();
      PairMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Box';

  static Page<Sample>? _$maybeValue(Box v) => v.maybeValue;
  static const Field<Box, Page<Sample>> _f$maybeValue = Field(
    'maybeValue',
    _$maybeValue,
    hook: SerializationRefused(),
  );
  static Page<IdList> _$nested(Box v) => v.nested;
  static const Field<Box, Page<IdList>> _f$nested = Field(
    'nested',
    _$nested,
    hook: SerializationRefused(),
  );
  static Page<int> _$numbers(Box v) => v.numbers;
  static const Field<Box, Page<int>> _f$numbers = Field(
    'numbers',
    _$numbers,
    hook: SerializationRefused(),
  );
  static Page<Sample> _$page(Box v) => v.page;
  static const Field<Box, Page<Sample>> _f$page = Field(
    'page',
    _$page,
    hook: SerializationRefused(),
  );
  static List<Pair<String, int?>> _$pairs(Box v) => v.pairs;
  static const Field<Box, List<Pair<String, int?>>> _f$pairs = Field(
    'pairs',
    _$pairs,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Box> fields = const {
    #maybeValue: _f$maybeValue,
    #nested: _f$nested,
    #numbers: _f$numbers,
    #page: _f$page,
    #pairs: _f$pairs,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Box _instantiate(DecodingData data) {
    return Box(
      maybeValue: data.dec(_f$maybeValue),
      nested: data.dec(_f$nested),
      numbers: data.dec(_f$numbers),
      page: data.dec(_f$page),
      pairs: data.dec(_f$pairs),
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
  PageCopyWith<$R, Page<Sample>, Page<Sample>, Sample>? get maybeValue;
  PageCopyWith<$R, Page<IdList>, Page<IdList>, IdList> get nested;
  PageCopyWith<$R, Page<int>, Page<int>, int> get numbers;
  PageCopyWith<$R, Page<Sample>, Page<Sample>, Sample> get page;
  ListCopyWith<
    $R,
    Pair<String, int?>,
    PairCopyWith<$R, Pair<String, int?>, Pair<String, int?>, String, int?>
  >
  get pairs;
  $R call({
    Page<Sample>? maybeValue,
    Page<IdList>? nested,
    Page<int>? numbers,
    Page<Sample>? page,
    List<Pair<String, int?>>? pairs,
  });
  BoxCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoxCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Box, $Out>
    implements BoxCopyWith<$R, Box, $Out> {
  _BoxCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Box> $mapper = BoxMapper.ensureInitialized();
  @override
  PageCopyWith<$R, Page<Sample>, Page<Sample>, Sample>? get maybeValue =>
      $value.maybeValue?.copyWith.$chain((v) => call(maybeValue: v));
  @override
  PageCopyWith<$R, Page<IdList>, Page<IdList>, IdList> get nested =>
      $value.nested.copyWith.$chain((v) => call(nested: v));
  @override
  PageCopyWith<$R, Page<int>, Page<int>, int> get numbers =>
      $value.numbers.copyWith.$chain((v) => call(numbers: v));
  @override
  PageCopyWith<$R, Page<Sample>, Page<Sample>, Sample> get page =>
      $value.page.copyWith.$chain((v) => call(page: v));
  @override
  ListCopyWith<
    $R,
    Pair<String, int?>,
    PairCopyWith<$R, Pair<String, int?>, Pair<String, int?>, String, int?>
  >
  get pairs => ListCopyWith(
    $value.pairs,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(pairs: v),
  );
  @override
  $R call({
    Object? maybeValue = $none,
    Page<IdList>? nested,
    Page<int>? numbers,
    Page<Sample>? page,
    List<Pair<String, int?>>? pairs,
  }) => $apply(
    FieldCopyWithData({
      if (maybeValue != $none) #maybeValue: maybeValue,
      if (nested != null) #nested: nested,
      if (numbers != null) #numbers: numbers,
      if (page != null) #page: page,
      if (pairs != null) #pairs: pairs,
    }),
  );
  @override
  Box $make(CopyWithData data) => Box(
    maybeValue: data.get(#maybeValue, or: $value.maybeValue),
    nested: data.get(#nested, or: $value.nested),
    numbers: data.get(#numbers, or: $value.numbers),
    page: data.get(#page, or: $value.page),
    pairs: data.get(#pairs, or: $value.pairs),
  );

  @override
  BoxCopyWith<$R2, Box, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _BoxCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

