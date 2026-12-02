// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'moments.dart';

class MomentsMapper extends ClassMapperBase<Moments> {
  MomentsMapper._();

  static MomentsMapper? _instance;
  static MomentsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MomentsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Moments';

  static OffsetDateTime _$at(Moments v) => v.at;
  static const Field<Moments, OffsetDateTime> _f$at = Field(
    'at',
    _$at,
    hook: SerializationRefused(),
  );
  static LocalTime _$clock(Moments v) => v.clock;
  static const Field<Moments, LocalTime> _f$clock = Field(
    'clock',
    _$clock,
    hook: SerializationRefused(),
  );
  static LocalDate _$day(Moments v) => v.day;
  static const Field<Moments, LocalDate> _f$day = Field(
    'day',
    _$day,
    hook: SerializationRefused(),
  );
  static Map<String, LocalDate> _$days(Moments v) => v.days;
  static const Field<Moments, Map<String, LocalDate>> _f$days = Field(
    'days',
    _$days,
    hook: SerializationRefused(),
  );
  static OffsetDateTime? _$maybeAt(Moments v) => v.maybeAt;
  static const Field<Moments, OffsetDateTime> _f$maybeAt = Field(
    'maybeAt',
    _$maybeAt,
    hook: SerializationRefused(),
  );
  static Duration _$span(Moments v) => v.span;
  static const Field<Moments, Duration> _f$span = Field(
    'span',
    _$span,
    hook: SerializationRefused(),
  );
  static List<Duration> _$spans(Moments v) => v.spans;
  static const Field<Moments, List<Duration>> _f$spans = Field(
    'spans',
    _$spans,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Moments> fields = const {
    #at: _f$at,
    #clock: _f$clock,
    #day: _f$day,
    #days: _f$days,
    #maybeAt: _f$maybeAt,
    #span: _f$span,
    #spans: _f$spans,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Moments _instantiate(DecodingData data) {
    return Moments(
      at: data.dec(_f$at),
      clock: data.dec(_f$clock),
      day: data.dec(_f$day),
      days: data.dec(_f$days),
      maybeAt: data.dec(_f$maybeAt),
      span: data.dec(_f$span),
      spans: data.dec(_f$spans),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin MomentsMappable {
  MomentsCopyWith<Moments, Moments, Moments> get copyWith =>
      _MomentsCopyWithImpl<Moments, Moments>(
        this as Moments,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return MomentsMapper.ensureInitialized().stringifyValue(this as Moments);
  }

  @override
  bool operator ==(Object other) {
    return MomentsMapper.ensureInitialized().equalsValue(
      this as Moments,
      other,
    );
  }

  @override
  int get hashCode {
    return MomentsMapper.ensureInitialized().hashValue(this as Moments);
  }
}

extension MomentsValueCopy<$R, $Out> on ObjectCopyWith<$R, Moments, $Out> {
  MomentsCopyWith<$R, Moments, $Out> get $asMoments =>
      $base.as((v, t, t2) => _MomentsCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class MomentsCopyWith<$R, $In extends Moments, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<$R, String, LocalDate, ObjectCopyWith<$R, LocalDate, LocalDate>>
  get days;
  ListCopyWith<$R, Duration, ObjectCopyWith<$R, Duration, Duration>> get spans;
  $R call({
    OffsetDateTime? at,
    LocalTime? clock,
    LocalDate? day,
    Map<String, LocalDate>? days,
    OffsetDateTime? maybeAt,
    Duration? span,
    List<Duration>? spans,
  });
  MomentsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _MomentsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, Moments, $Out>
    implements MomentsCopyWith<$R, Moments, $Out> {
  _MomentsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Moments> $mapper =
      MomentsMapper.ensureInitialized();
  @override
  MapCopyWith<$R, String, LocalDate, ObjectCopyWith<$R, LocalDate, LocalDate>>
  get days => MapCopyWith(
    $value.days,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(days: v),
  );
  @override
  ListCopyWith<$R, Duration, ObjectCopyWith<$R, Duration, Duration>>
  get spans => ListCopyWith(
    $value.spans,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(spans: v),
  );
  @override
  $R call({
    OffsetDateTime? at,
    LocalTime? clock,
    LocalDate? day,
    Map<String, LocalDate>? days,
    Object? maybeAt = $none,
    Duration? span,
    List<Duration>? spans,
  }) => $apply(
    FieldCopyWithData({
      if (at != null) #at: at,
      if (clock != null) #clock: clock,
      if (day != null) #day: day,
      if (days != null) #days: days,
      if (maybeAt != $none) #maybeAt: maybeAt,
      if (span != null) #span: span,
      if (spans != null) #spans: spans,
    }),
  );
  @override
  Moments $make(CopyWithData data) => Moments(
    at: data.get(#at, or: $value.at),
    clock: data.get(#clock, or: $value.clock),
    day: data.get(#day, or: $value.day),
    days: data.get(#days, or: $value.days),
    maybeAt: data.get(#maybeAt, or: $value.maybeAt),
    span: data.get(#span, or: $value.span),
    spans: data.get(#spans, or: $value.spans),
  );

  @override
  MomentsCopyWith<$R2, Moments, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _MomentsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

