// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'leaf.dart';

class LeafMapper extends ClassMapperBase<Leaf> {
  LeafMapper._();

  static LeafMapper? _instance;
  static LeafMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = LeafMapper._());
      MidMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Leaf';

  static UuidValue _$id(Leaf v) => v.id;
  static const Field<Leaf, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$kind(Leaf v) => v.kind;
  static const Field<Leaf, String> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$createdAt(Leaf v) => v.createdAt;
  static const Field<Leaf, OffsetDateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
    hook: SerializationRefused(),
  );
  static int? _$zoom(Leaf v) => v.zoom;
  static const Field<Leaf, int> _f$zoom = Field(
    'zoom',
    _$zoom,
    hook: SerializationRefused(),
  );
  static String? _$note(Leaf v) => v.note;
  static const Field<Leaf, String> _f$note = Field(
    'note',
    _$note,
    hook: SerializationRefused(),
  );
  static String _$title(Leaf v) => v.title;
  static const Field<Leaf, String> _f$title = Field(
    'title',
    _$title,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Leaf> fields = const {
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

  static Leaf _instantiate(DecodingData data) {
    return Leaf(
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

mixin LeafMappable {
  LeafCopyWith<Leaf, Leaf, Leaf> get copyWith =>
      _LeafCopyWithImpl<Leaf, Leaf>(this as Leaf, $identity, $identity);
  @override
  String toString() {
    return LeafMapper.ensureInitialized().stringifyValue(this as Leaf);
  }

  @override
  bool operator ==(Object other) {
    return LeafMapper.ensureInitialized().equalsValue(this as Leaf, other);
  }

  @override
  int get hashCode {
    return LeafMapper.ensureInitialized().hashValue(this as Leaf);
  }
}

extension LeafValueCopy<$R, $Out> on ObjectCopyWith<$R, Leaf, $Out> {
  LeafCopyWith<$R, Leaf, $Out> get $asLeaf =>
      $base.as((v, t, t2) => _LeafCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class LeafCopyWith<$R, $In extends Leaf, $Out>
    implements MidCopyWith<$R, $In, $Out> {
  @override
  $R call({
    UuidValue? id,
    String? kind,
    OffsetDateTime? createdAt,
    int? zoom,
    String? note,
    String? title,
  });
  LeafCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _LeafCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Leaf, $Out>
    implements LeafCopyWith<$R, Leaf, $Out> {
  _LeafCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Leaf> $mapper = LeafMapper.ensureInitialized();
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
  Leaf $make(CopyWithData data) => Leaf(
    id: data.get(#id, or: $value.id),
    kind: data.get(#kind, or: $value.kind),
    createdAt: data.get(#createdAt, or: $value.createdAt),
    zoom: data.get(#zoom, or: $value.zoom),
    note: data.get(#note, or: $value.note),
    title: data.get(#title, or: $value.title),
  );

  @override
  LeafCopyWith<$R2, Leaf, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _LeafCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

