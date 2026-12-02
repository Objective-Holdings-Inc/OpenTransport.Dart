// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'event.dart';

class EventMapper extends ClassMapperBase<Event> {
  EventMapper._();

  static EventMapper? _instance;
  static EventMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EventMapper._());
      StartedMapper.ensureInitialized();
      StoppedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Event';

  static UuidValue _$source(Event v) => v.source;
  static const Field<Event, UuidValue> _f$source = Field(
    'source',
    _$source,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$at(Event v) => v.at;
  static const Field<Event, OffsetDateTime> _f$at = Field(
    'at',
    _$at,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Event> fields = const {#source: _f$source, #at: _f$at};

  @override
  final MappingHook hook = const SerializationRefused();
  static Event _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Event');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin EventMappable {
  EventCopyWith<Event, Event, Event> get copyWith;
}

abstract class EventCopyWith<$R, $In extends Event, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({UuidValue? source, OffsetDateTime? at});
  EventCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class StartedMapper extends ClassMapperBase<Started> {
  StartedMapper._();

  static StartedMapper? _instance;
  static StartedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = StartedMapper._());
      EventMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Started';

  static UuidValue _$source(Started v) => v.source;
  static const Field<Started, UuidValue> _f$source = Field(
    'source',
    _$source,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$at(Started v) => v.at;
  static const Field<Started, OffsetDateTime> _f$at = Field(
    'at',
    _$at,
    hook: SerializationRefused(),
  );
  static String _$plan(Started v) => v.plan;
  static const Field<Started, String> _f$plan = Field(
    'plan',
    _$plan,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Started> fields = const {
    #source: _f$source,
    #at: _f$at,
    #plan: _f$plan,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Started _instantiate(DecodingData data) {
    return Started(
      source: data.dec(_f$source),
      at: data.dec(_f$at),
      plan: data.dec(_f$plan),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin StartedMappable {
  StartedCopyWith<Started, Started, Started> get copyWith =>
      _StartedCopyWithImpl<Started, Started>(
        this as Started,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return StartedMapper.ensureInitialized().stringifyValue(this as Started);
  }

  @override
  bool operator ==(Object other) {
    return StartedMapper.ensureInitialized().equalsValue(
      this as Started,
      other,
    );
  }

  @override
  int get hashCode {
    return StartedMapper.ensureInitialized().hashValue(this as Started);
  }
}

extension StartedValueCopy<$R, $Out> on ObjectCopyWith<$R, Started, $Out> {
  StartedCopyWith<$R, Started, $Out> get $asStarted =>
      $base.as((v, t, t2) => _StartedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class StartedCopyWith<$R, $In extends Started, $Out>
    implements EventCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? source, OffsetDateTime? at, String? plan});
  StartedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _StartedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, Started, $Out>
    implements StartedCopyWith<$R, Started, $Out> {
  _StartedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Started> $mapper =
      StartedMapper.ensureInitialized();
  @override
  $R call({UuidValue? source, OffsetDateTime? at, String? plan}) => $apply(
    FieldCopyWithData({
      if (source != null) #source: source,
      if (at != null) #at: at,
      if (plan != null) #plan: plan,
    }),
  );
  @override
  Started $make(CopyWithData data) => Started(
    source: data.get(#source, or: $value.source),
    at: data.get(#at, or: $value.at),
    plan: data.get(#plan, or: $value.plan),
  );

  @override
  StartedCopyWith<$R2, Started, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _StartedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class StoppedMapper extends ClassMapperBase<Stopped> {
  StoppedMapper._();

  static StoppedMapper? _instance;
  static StoppedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = StoppedMapper._());
      EventMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Stopped';

  static UuidValue _$source(Stopped v) => v.source;
  static const Field<Stopped, UuidValue> _f$source = Field(
    'source',
    _$source,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$at(Stopped v) => v.at;
  static const Field<Stopped, OffsetDateTime> _f$at = Field(
    'at',
    _$at,
    hook: SerializationRefused(),
  );
  static String? _$reason(Stopped v) => v.reason;
  static const Field<Stopped, String> _f$reason = Field(
    'reason',
    _$reason,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Stopped> fields = const {
    #source: _f$source,
    #at: _f$at,
    #reason: _f$reason,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Stopped _instantiate(DecodingData data) {
    return Stopped(
      source: data.dec(_f$source),
      at: data.dec(_f$at),
      reason: data.dec(_f$reason),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin StoppedMappable {
  StoppedCopyWith<Stopped, Stopped, Stopped> get copyWith =>
      _StoppedCopyWithImpl<Stopped, Stopped>(
        this as Stopped,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return StoppedMapper.ensureInitialized().stringifyValue(this as Stopped);
  }

  @override
  bool operator ==(Object other) {
    return StoppedMapper.ensureInitialized().equalsValue(
      this as Stopped,
      other,
    );
  }

  @override
  int get hashCode {
    return StoppedMapper.ensureInitialized().hashValue(this as Stopped);
  }
}

extension StoppedValueCopy<$R, $Out> on ObjectCopyWith<$R, Stopped, $Out> {
  StoppedCopyWith<$R, Stopped, $Out> get $asStopped =>
      $base.as((v, t, t2) => _StoppedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class StoppedCopyWith<$R, $In extends Stopped, $Out>
    implements EventCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? source, OffsetDateTime? at, String? reason});
  StoppedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _StoppedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, Stopped, $Out>
    implements StoppedCopyWith<$R, Stopped, $Out> {
  _StoppedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Stopped> $mapper =
      StoppedMapper.ensureInitialized();
  @override
  $R call({UuidValue? source, OffsetDateTime? at, Object? reason = $none}) =>
      $apply(
        FieldCopyWithData({
          if (source != null) #source: source,
          if (at != null) #at: at,
          if (reason != $none) #reason: reason,
        }),
      );
  @override
  Stopped $make(CopyWithData data) => Stopped(
    source: data.get(#source, or: $value.source),
    at: data.get(#at, or: $value.at),
    reason: data.get(#reason, or: $value.reason),
  );

  @override
  StoppedCopyWith<$R2, Stopped, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _StoppedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

