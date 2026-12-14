// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'more.dart';

class MoreMapper extends ClassMapperBase<More> {
  MoreMapper._();

  static MoreMapper? _instance;
  static MoreMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MoreMapper._());
      WrapperMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'More';

  static Map<String, LocalTime> _$clockMap(More v) => v.clockMap;
  static const Field<More, Map<String, LocalTime>> _f$clockMap = Field(
    'clockMap',
    _$clockMap,
    hook: SerializationRefused(),
  );
  static List<LocalDate> _$dates(More v) => v.dates;
  static const Field<More, List<LocalDate>> _f$dates = Field(
    'dates',
    _$dates,
    hook: SerializationRefused(),
  );
  static Wrapper<int> _$wrapped(More v) => v.wrapped;
  static const Field<More, Wrapper<int>> _f$wrapped = Field(
    'wrapped',
    _$wrapped,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<More> fields = const {
    #clockMap: _f$clockMap,
    #dates: _f$dates,
    #wrapped: _f$wrapped,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static More _instantiate(DecodingData data) {
    return More(
      clockMap: data.dec(_f$clockMap),
      dates: data.dec(_f$dates),
      wrapped: data.dec(_f$wrapped),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin MoreMappable {
  MoreCopyWith<More, More, More> get copyWith =>
      _MoreCopyWithImpl<More, More>(this as More, $identity, $identity);
  @override
  String toString() {
    return MoreMapper.ensureInitialized().stringifyValue(this as More);
  }

  @override
  bool operator ==(Object other) {
    return MoreMapper.ensureInitialized().equalsValue(this as More, other);
  }

  @override
  int get hashCode {
    return MoreMapper.ensureInitialized().hashValue(this as More);
  }
}

extension MoreValueCopy<$R, $Out> on ObjectCopyWith<$R, More, $Out> {
  MoreCopyWith<$R, More, $Out> get $asMore =>
      $base.as((v, t, t2) => _MoreCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class MoreCopyWith<$R, $In extends More, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<$R, String, LocalTime, ObjectCopyWith<$R, LocalTime, LocalTime>>
  get clockMap;
  ListCopyWith<$R, LocalDate, ObjectCopyWith<$R, LocalDate, LocalDate>>
  get dates;
  WrapperCopyWith<$R, Wrapper<int>, Wrapper<int>, int> get wrapped;
  $R call({
    Map<String, LocalTime>? clockMap,
    List<LocalDate>? dates,
    Wrapper<int>? wrapped,
  });
  MoreCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _MoreCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, More, $Out>
    implements MoreCopyWith<$R, More, $Out> {
  _MoreCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<More> $mapper = MoreMapper.ensureInitialized();
  @override
  MapCopyWith<$R, String, LocalTime, ObjectCopyWith<$R, LocalTime, LocalTime>>
  get clockMap => MapCopyWith(
    $value.clockMap,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(clockMap: v),
  );
  @override
  ListCopyWith<$R, LocalDate, ObjectCopyWith<$R, LocalDate, LocalDate>>
  get dates => ListCopyWith(
    $value.dates,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(dates: v),
  );
  @override
  WrapperCopyWith<$R, Wrapper<int>, Wrapper<int>, int> get wrapped =>
      $value.wrapped.copyWith.$chain((v) => call(wrapped: v));
  @override
  $R call({
    Map<String, LocalTime>? clockMap,
    List<LocalDate>? dates,
    Wrapper<int>? wrapped,
  }) => $apply(
    FieldCopyWithData({
      if (clockMap != null) #clockMap: clockMap,
      if (dates != null) #dates: dates,
      if (wrapped != null) #wrapped: wrapped,
    }),
  );
  @override
  More $make(CopyWithData data) => More(
    clockMap: data.get(#clockMap, or: $value.clockMap),
    dates: data.get(#dates, or: $value.dates),
    wrapped: data.get(#wrapped, or: $value.wrapped),
  );

  @override
  MoreCopyWith<$R2, More, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _MoreCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

