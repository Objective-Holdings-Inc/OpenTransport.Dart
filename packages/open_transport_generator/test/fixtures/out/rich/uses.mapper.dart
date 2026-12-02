// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'uses.dart';

class UsesMapper extends ClassMapperBase<Uses> {
  UsesMapper._();

  static UsesMapper? _instance;
  static UsesMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UsesMapper._());
      ChainMapper.ensureInitialized();
      EventMapper.ensureInitialized();
      LetterMapper.ensureInitialized();
      PageMapper.ensureInitialized();
      ShapeMapper.ensureInitialized();
      TreeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Uses';

  static Map<UuidValue, Decimal128> _$amounts(Uses v) => v.amounts;
  static const Field<Uses, Map<UuidValue, Decimal128>> _f$amounts = Field(
    'amounts',
    _$amounts,
    hook: SerializationRefused(),
  );
  static Chain<int> _$chain(Uses v) => v.chain;
  static const Field<Uses, Chain<int>> _f$chain = Field(
    'chain',
    _$chain,
    hook: SerializationRefused(),
  );
  static List<LocalTime> _$clocks(Uses v) => v.clocks;
  static const Field<Uses, List<LocalTime>> _f$clocks = Field(
    'clocks',
    _$clocks,
    hook: SerializationRefused(),
  );
  static List<Event> _$events(Uses v) => v.events;
  static const Field<Uses, List<Event>> _f$events = Field(
    'events',
    _$events,
    hook: SerializationRefused(),
  );
  static List<Letter> _$letters(Uses v) => v.letters;
  static const Field<Uses, List<Letter>> _f$letters = Field(
    'letters',
    _$letters,
    hook: SerializationRefused(),
  );
  static List<Level> _$levels(Uses v) => v.levels;
  static const Field<Uses, List<Level>> _f$levels = Field(
    'levels',
    _$levels,
    hook: SerializationRefused(),
  );
  static Mask64? _$mask(Uses v) => v.mask;
  static const Field<Uses, Mask64> _f$mask = Field(
    'mask',
    _$mask,
    hook: SerializationRefused(),
  );
  static LocalTime? _$maybeClock(Uses v) => v.maybeClock;
  static const Field<Uses, LocalTime> _f$maybeClock = Field(
    'maybeClock',
    _$maybeClock,
    hook: SerializationRefused(),
  );
  static LocalDate? _$maybeDay(Uses v) => v.maybeDay;
  static const Field<Uses, LocalDate> _f$maybeDay = Field(
    'maybeDay',
    _$maybeDay,
    hook: SerializationRefused(),
  );
  static Duration? _$maybeSpan(Uses v) => v.maybeSpan;
  static const Field<Uses, Duration> _f$maybeSpan = Field(
    'maybeSpan',
    _$maybeSpan,
    hook: SerializationRefused(),
  );
  static List<Permission> _$permissions(Uses v) => v.permissions;
  static const Field<Uses, List<Permission>> _f$permissions = Field(
    'permissions',
    _$permissions,
    hook: SerializationRefused(),
  );
  static Page<Decimal128> _$prices(Uses v) => v.prices;
  static const Field<Uses, Page<Decimal128>> _f$prices = Field(
    'prices',
    _$prices,
    hook: SerializationRefused(),
  );
  static Map<String, Shape> _$shapes(Uses v) => v.shapes;
  static const Field<Uses, Map<String, Shape>> _f$shapes = Field(
    'shapes',
    _$shapes,
    hook: SerializationRefused(),
  );
  static Map<UuidValue, Duration> _$spans(Uses v) => v.spans;
  static const Field<Uses, Map<UuidValue, Duration>> _f$spans = Field(
    'spans',
    _$spans,
    hook: SerializationRefused(),
  );
  static List<Tree> _$trees(Uses v) => v.trees;
  static const Field<Uses, List<Tree>> _f$trees = Field(
    'trees',
    _$trees,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Uses> fields = const {
    #amounts: _f$amounts,
    #chain: _f$chain,
    #clocks: _f$clocks,
    #events: _f$events,
    #letters: _f$letters,
    #levels: _f$levels,
    #mask: _f$mask,
    #maybeClock: _f$maybeClock,
    #maybeDay: _f$maybeDay,
    #maybeSpan: _f$maybeSpan,
    #permissions: _f$permissions,
    #prices: _f$prices,
    #shapes: _f$shapes,
    #spans: _f$spans,
    #trees: _f$trees,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Uses _instantiate(DecodingData data) {
    return Uses(
      amounts: data.dec(_f$amounts),
      chain: data.dec(_f$chain),
      clocks: data.dec(_f$clocks),
      events: data.dec(_f$events),
      letters: data.dec(_f$letters),
      levels: data.dec(_f$levels),
      mask: data.dec(_f$mask),
      maybeClock: data.dec(_f$maybeClock),
      maybeDay: data.dec(_f$maybeDay),
      maybeSpan: data.dec(_f$maybeSpan),
      permissions: data.dec(_f$permissions),
      prices: data.dec(_f$prices),
      shapes: data.dec(_f$shapes),
      spans: data.dec(_f$spans),
      trees: data.dec(_f$trees),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin UsesMappable {
  UsesCopyWith<Uses, Uses, Uses> get copyWith =>
      _UsesCopyWithImpl<Uses, Uses>(this as Uses, $identity, $identity);
  @override
  String toString() {
    return UsesMapper.ensureInitialized().stringifyValue(this as Uses);
  }

  @override
  bool operator ==(Object other) {
    return UsesMapper.ensureInitialized().equalsValue(this as Uses, other);
  }

  @override
  int get hashCode {
    return UsesMapper.ensureInitialized().hashValue(this as Uses);
  }
}

extension UsesValueCopy<$R, $Out> on ObjectCopyWith<$R, Uses, $Out> {
  UsesCopyWith<$R, Uses, $Out> get $asUses =>
      $base.as((v, t, t2) => _UsesCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class UsesCopyWith<$R, $In extends Uses, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<
    $R,
    UuidValue,
    Decimal128,
    ObjectCopyWith<$R, Decimal128, Decimal128>
  >
  get amounts;
  ChainCopyWith<$R, Chain<int>, Chain<int>, int> get chain;
  ListCopyWith<$R, LocalTime, ObjectCopyWith<$R, LocalTime, LocalTime>>
  get clocks;
  ListCopyWith<$R, Event, EventCopyWith<$R, Event, Event>> get events;
  ListCopyWith<$R, Letter, LetterCopyWith<$R, Letter, Letter>> get letters;
  ListCopyWith<$R, Level, ObjectCopyWith<$R, Level, Level>> get levels;
  ListCopyWith<$R, Permission, ObjectCopyWith<$R, Permission, Permission>>
  get permissions;
  PageCopyWith<$R, Page<Decimal128>, Page<Decimal128>, Decimal128> get prices;
  MapCopyWith<$R, String, Shape, ShapeCopyWith<$R, Shape, Shape>> get shapes;
  MapCopyWith<$R, UuidValue, Duration, ObjectCopyWith<$R, Duration, Duration>>
  get spans;
  ListCopyWith<$R, Tree, TreeCopyWith<$R, Tree, Tree>> get trees;
  $R call({
    Map<UuidValue, Decimal128>? amounts,
    Chain<int>? chain,
    List<LocalTime>? clocks,
    List<Event>? events,
    List<Letter>? letters,
    List<Level>? levels,
    Mask64? mask,
    LocalTime? maybeClock,
    LocalDate? maybeDay,
    Duration? maybeSpan,
    List<Permission>? permissions,
    Page<Decimal128>? prices,
    Map<String, Shape>? shapes,
    Map<UuidValue, Duration>? spans,
    List<Tree>? trees,
  });
  UsesCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _UsesCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Uses, $Out>
    implements UsesCopyWith<$R, Uses, $Out> {
  _UsesCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Uses> $mapper = UsesMapper.ensureInitialized();
  @override
  MapCopyWith<
    $R,
    UuidValue,
    Decimal128,
    ObjectCopyWith<$R, Decimal128, Decimal128>
  >
  get amounts => MapCopyWith(
    $value.amounts,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(amounts: v),
  );
  @override
  ChainCopyWith<$R, Chain<int>, Chain<int>, int> get chain =>
      $value.chain.copyWith.$chain((v) => call(chain: v));
  @override
  ListCopyWith<$R, LocalTime, ObjectCopyWith<$R, LocalTime, LocalTime>>
  get clocks => ListCopyWith(
    $value.clocks,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(clocks: v),
  );
  @override
  ListCopyWith<$R, Event, EventCopyWith<$R, Event, Event>> get events =>
      ListCopyWith(
        $value.events,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(events: v),
      );
  @override
  ListCopyWith<$R, Letter, LetterCopyWith<$R, Letter, Letter>> get letters =>
      ListCopyWith(
        $value.letters,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(letters: v),
      );
  @override
  ListCopyWith<$R, Level, ObjectCopyWith<$R, Level, Level>> get levels =>
      ListCopyWith(
        $value.levels,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(levels: v),
      );
  @override
  ListCopyWith<$R, Permission, ObjectCopyWith<$R, Permission, Permission>>
  get permissions => ListCopyWith(
    $value.permissions,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(permissions: v),
  );
  @override
  PageCopyWith<$R, Page<Decimal128>, Page<Decimal128>, Decimal128> get prices =>
      $value.prices.copyWith.$chain((v) => call(prices: v));
  @override
  MapCopyWith<$R, String, Shape, ShapeCopyWith<$R, Shape, Shape>> get shapes =>
      MapCopyWith(
        $value.shapes,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(shapes: v),
      );
  @override
  MapCopyWith<$R, UuidValue, Duration, ObjectCopyWith<$R, Duration, Duration>>
  get spans => MapCopyWith(
    $value.spans,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(spans: v),
  );
  @override
  ListCopyWith<$R, Tree, TreeCopyWith<$R, Tree, Tree>> get trees =>
      ListCopyWith(
        $value.trees,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(trees: v),
      );
  @override
  $R call({
    Map<UuidValue, Decimal128>? amounts,
    Chain<int>? chain,
    List<LocalTime>? clocks,
    List<Event>? events,
    List<Letter>? letters,
    List<Level>? levels,
    Object? mask = $none,
    Object? maybeClock = $none,
    Object? maybeDay = $none,
    Object? maybeSpan = $none,
    List<Permission>? permissions,
    Page<Decimal128>? prices,
    Map<String, Shape>? shapes,
    Map<UuidValue, Duration>? spans,
    List<Tree>? trees,
  }) => $apply(
    FieldCopyWithData({
      if (amounts != null) #amounts: amounts,
      if (chain != null) #chain: chain,
      if (clocks != null) #clocks: clocks,
      if (events != null) #events: events,
      if (letters != null) #letters: letters,
      if (levels != null) #levels: levels,
      if (mask != $none) #mask: mask,
      if (maybeClock != $none) #maybeClock: maybeClock,
      if (maybeDay != $none) #maybeDay: maybeDay,
      if (maybeSpan != $none) #maybeSpan: maybeSpan,
      if (permissions != null) #permissions: permissions,
      if (prices != null) #prices: prices,
      if (shapes != null) #shapes: shapes,
      if (spans != null) #spans: spans,
      if (trees != null) #trees: trees,
    }),
  );
  @override
  Uses $make(CopyWithData data) => Uses(
    amounts: data.get(#amounts, or: $value.amounts),
    chain: data.get(#chain, or: $value.chain),
    clocks: data.get(#clocks, or: $value.clocks),
    events: data.get(#events, or: $value.events),
    letters: data.get(#letters, or: $value.letters),
    levels: data.get(#levels, or: $value.levels),
    mask: data.get(#mask, or: $value.mask),
    maybeClock: data.get(#maybeClock, or: $value.maybeClock),
    maybeDay: data.get(#maybeDay, or: $value.maybeDay),
    maybeSpan: data.get(#maybeSpan, or: $value.maybeSpan),
    permissions: data.get(#permissions, or: $value.permissions),
    prices: data.get(#prices, or: $value.prices),
    shapes: data.get(#shapes, or: $value.shapes),
    spans: data.get(#spans, or: $value.spans),
    trees: data.get(#trees, or: $value.trees),
  );

  @override
  UsesCopyWith<$R2, Uses, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _UsesCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

