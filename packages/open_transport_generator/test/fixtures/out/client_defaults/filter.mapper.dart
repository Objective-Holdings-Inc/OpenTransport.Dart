// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'filter.dart';

class FilterMapper extends ClassMapperBase<Filter> {
  FilterMapper._();

  static FilterMapper? _instance;
  static FilterMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FilterMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Filter';

  static bool _$include(Filter v) => v.include;
  static const Field<Filter, bool> _f$include = Field(
    'include',
    _$include,
    opt: true,
    def: true,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Filter> fields = const {#include: _f$include};

  @override
  final MappingHook hook = const SerializationRefused();
  static Filter _instantiate(DecodingData data) {
    return Filter(include: data.dec(_f$include));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin FilterMappable {
  FilterCopyWith<Filter, Filter, Filter> get copyWith =>
      _FilterCopyWithImpl<Filter, Filter>(this as Filter, $identity, $identity);
  @override
  String toString() {
    return FilterMapper.ensureInitialized().stringifyValue(this as Filter);
  }

  @override
  bool operator ==(Object other) {
    return FilterMapper.ensureInitialized().equalsValue(this as Filter, other);
  }

  @override
  int get hashCode {
    return FilterMapper.ensureInitialized().hashValue(this as Filter);
  }
}

extension FilterValueCopy<$R, $Out> on ObjectCopyWith<$R, Filter, $Out> {
  FilterCopyWith<$R, Filter, $Out> get $asFilter =>
      $base.as((v, t, t2) => _FilterCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class FilterCopyWith<$R, $In extends Filter, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({bool? include});
  FilterCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _FilterCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Filter, $Out>
    implements FilterCopyWith<$R, Filter, $Out> {
  _FilterCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Filter> $mapper = FilterMapper.ensureInitialized();
  @override
  $R call({bool? include}) =>
      $apply(FieldCopyWithData({if (include != null) #include: include}));
  @override
  Filter $make(CopyWithData data) =>
      Filter(include: data.get(#include, or: $value.include));

  @override
  FilterCopyWith<$R2, Filter, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _FilterCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

