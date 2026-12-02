// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'sample.dart';

class SampleMapper extends ClassMapperBase<Sample> {
  SampleMapper._();

  static SampleMapper? _instance;
  static SampleMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SampleMapper._());
      LocatedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Sample';

  static UuidValue _$id(Sample v) => v.id;
  static const Field<Sample, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$kind(Sample v) => v.kind;
  static const Field<Sample, String> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$createdAt(Sample v) => v.createdAt;
  static const Field<Sample, OffsetDateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
    hook: SerializationRefused(),
  );
  static int? _$zoom(Sample v) => v.zoom;
  static const Field<Sample, int> _f$zoom = Field(
    'zoom',
    _$zoom,
    hook: SerializationRefused(),
  );
  static String? _$note(Sample v) => v.note;
  static const Field<Sample, String> _f$note = Field(
    'note',
    _$note,
    hook: SerializationRefused(),
  );
  static String _$title(Sample v) => v.title;
  static const Field<Sample, String> _f$title = Field(
    'title',
    _$title,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Sample> fields = const {
    #id: _f$id,
    #kind: _f$kind,
    #createdAt: _f$createdAt,
    #zoom: _f$zoom,
    #note: _f$note,
    #title: _f$title,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = ChainedHook([
    SerializationRefused(),
    SerializationRefused(),
  ]);

  static Sample _instantiate(DecodingData data) {
    return Sample(
      id: data.dec(_f$id),
      kind: data.dec(_f$kind),
      createdAt: data.dec(_f$createdAt),
      zoom: data.dec(_f$zoom),
      note: data.dec(_f$note),
      title: data.dec(_f$title),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SampleMappable {
  SampleCopyWith<Sample, Sample, Sample> get copyWith =>
      _SampleCopyWithImpl<Sample, Sample>(this as Sample, $identity, $identity);
  @override
  String toString() {
    return SampleMapper.ensureInitialized().stringifyValue(this as Sample);
  }

  @override
  bool operator ==(Object other) {
    return SampleMapper.ensureInitialized().equalsValue(this as Sample, other);
  }

  @override
  int get hashCode {
    return SampleMapper.ensureInitialized().hashValue(this as Sample);
  }
}

extension SampleValueCopy<$R, $Out> on ObjectCopyWith<$R, Sample, $Out> {
  SampleCopyWith<$R, Sample, $Out> get $asSample =>
      $base.as((v, t, t2) => _SampleCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SampleCopyWith<$R, $In extends Sample, $Out>
    implements LocatedCopyWith<$R, $In, $Out> {
  @override
  $R call({
    UuidValue? id,
    String? kind,
    OffsetDateTime? createdAt,
    int? zoom,
    String? note,
    String? title,
  });
  SampleCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SampleCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Sample, $Out>
    implements SampleCopyWith<$R, Sample, $Out> {
  _SampleCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Sample> $mapper = SampleMapper.ensureInitialized();
  @override
  $R call({
    UuidValue? id,
    String? kind,
    OffsetDateTime? createdAt,
    Object? zoom = $none,
    Object? note = $none,
    String? title,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (kind != null) #kind: kind,
      if (createdAt != null) #createdAt: createdAt,
      if (zoom != $none) #zoom: zoom,
      if (note != $none) #note: note,
      if (title != null) #title: title,
    }),
  );
  @override
  Sample $make(CopyWithData data) => Sample(
    id: data.get(#id, or: $value.id),
    kind: data.get(#kind, or: $value.kind),
    createdAt: data.get(#createdAt, or: $value.createdAt),
    zoom: data.get(#zoom, or: $value.zoom),
    note: data.get(#note, or: $value.note),
    title: data.get(#title, or: $value.title),
  );

  @override
  SampleCopyWith<$R2, Sample, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SampleCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

