// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'query.dart';

class QueryMapper extends ClassMapperBase<Query> {
  QueryMapper._();

  static QueryMapper? _instance;
  static QueryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = QueryMapper._());
      FilterMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Query';

  static Filter _$filter(Query v) => v.filter;
  static const Field<Query, Filter> _f$filter = Field(
    'filter',
    _$filter,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Query> fields = const {#filter: _f$filter};

  @override
  final MappingHook hook = const SerializationRefused();
  static Query _instantiate(DecodingData data) {
    return Query(filter: data.dec(_f$filter));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin QueryMappable {
  QueryCopyWith<Query, Query, Query> get copyWith =>
      _QueryCopyWithImpl<Query, Query>(this as Query, $identity, $identity);
  @override
  String toString() {
    return QueryMapper.ensureInitialized().stringifyValue(this as Query);
  }

  @override
  bool operator ==(Object other) {
    return QueryMapper.ensureInitialized().equalsValue(this as Query, other);
  }

  @override
  int get hashCode {
    return QueryMapper.ensureInitialized().hashValue(this as Query);
  }
}

extension QueryValueCopy<$R, $Out> on ObjectCopyWith<$R, Query, $Out> {
  QueryCopyWith<$R, Query, $Out> get $asQuery =>
      $base.as((v, t, t2) => _QueryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class QueryCopyWith<$R, $In extends Query, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  FilterCopyWith<$R, Filter, Filter> get filter;
  $R call({Filter? filter});
  QueryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _QueryCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Query, $Out>
    implements QueryCopyWith<$R, Query, $Out> {
  _QueryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Query> $mapper = QueryMapper.ensureInitialized();
  @override
  FilterCopyWith<$R, Filter, Filter> get filter =>
      $value.filter.copyWith.$chain((v) => call(filter: v));
  @override
  $R call({Filter? filter}) =>
      $apply(FieldCopyWithData({if (filter != null) #filter: filter}));
  @override
  Query $make(CopyWithData data) =>
      Query(filter: data.get(#filter, or: $value.filter));

  @override
  QueryCopyWith<$R2, Query, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _QueryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

