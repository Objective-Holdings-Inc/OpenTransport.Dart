// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'survey_output.dart';

class SurveyMapper extends ClassMapperBase<Survey> {
  SurveyMapper._();

  static SurveyMapper? _instance;
  static SurveyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyMapper._());
      SurveyOutputMapper.ensureInitialized();
      ShapeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Survey';

  static UuidValue _$id(Survey v) => v.id;
  static const Field<Survey, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static OffsetDateTime _$createdAt(Survey v) => v.createdAt;
  static const Field<Survey, OffsetDateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
    hook: SerializationRefused(),
  );
  static UuidValue? _$owner(Survey v) => v.owner;
  static const Field<Survey, UuidValue> _f$owner = Field(
    'owner',
    _$owner,
    hook: SerializationRefused(),
  );
  static Shape? _$shape(Survey v) => v.shape;
  static const Field<Survey, Shape> _f$shape = Field(
    'shape',
    _$shape,
    hook: SerializationRefused(),
  );
  static SurveyStatus _$status(Survey v) => v.status;
  static const Field<Survey, SurveyStatus> _f$status = Field(
    'status',
    _$status,
    hook: SerializationRefused(),
  );
  static List<String> _$tags(Survey v) => v.tags;
  static const Field<Survey, List<String>> _f$tags = Field(
    'tags',
    _$tags,
    hook: SerializationRefused(),
  );
  static String _$title(Survey v) => v.title;
  static const Field<Survey, String> _f$title = Field(
    'title',
    _$title,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Survey> fields = const {
    #id: _f$id,
    #createdAt: _f$createdAt,
    #owner: _f$owner,
    #shape: _f$shape,
    #status: _f$status,
    #tags: _f$tags,
    #title: _f$title,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Survey _instantiate(DecodingData data) {
    return Survey(
      id: data.dec(_f$id),
      createdAt: data.dec(_f$createdAt),
      owner: data.dec(_f$owner),
      shape: data.dec(_f$shape),
      status: data.dec(_f$status),
      tags: data.dec(_f$tags),
      title: data.dec(_f$title),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SurveyMappable {
  SurveyCopyWith<Survey, Survey, Survey> get copyWith =>
      _SurveyCopyWithImpl<Survey, Survey>(this as Survey, $identity, $identity);
  @override
  String toString() {
    return SurveyMapper.ensureInitialized().stringifyValue(this as Survey);
  }

  @override
  bool operator ==(Object other) {
    return SurveyMapper.ensureInitialized().equalsValue(this as Survey, other);
  }

  @override
  int get hashCode {
    return SurveyMapper.ensureInitialized().hashValue(this as Survey);
  }
}

extension SurveyValueCopy<$R, $Out> on ObjectCopyWith<$R, Survey, $Out> {
  SurveyCopyWith<$R, Survey, $Out> get $asSurvey =>
      $base.as((v, t, t2) => _SurveyCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SurveyCopyWith<$R, $In extends Survey, $Out>
    implements SurveyOutputCopyWith<$R, $In, $Out> {
  ShapeCopyWith<$R, Shape, Shape>? get shape;
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get tags;
  @override
  $R call({
    UuidValue? id,
    OffsetDateTime? createdAt,
    UuidValue? owner,
    Shape? shape,
    SurveyStatus? status,
    List<String>? tags,
    String? title,
  });
  SurveyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SurveyCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Survey, $Out>
    implements SurveyCopyWith<$R, Survey, $Out> {
  _SurveyCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Survey> $mapper = SurveyMapper.ensureInitialized();
  @override
  ShapeCopyWith<$R, Shape, Shape>? get shape =>
      $value.shape?.copyWith.$chain((v) => call(shape: v));
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get tags =>
      ListCopyWith(
        $value.tags,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(tags: v),
      );
  @override
  $R call({
    UuidValue? id,
    OffsetDateTime? createdAt,
    Object? owner = $none,
    Object? shape = $none,
    SurveyStatus? status,
    List<String>? tags,
    String? title,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (createdAt != null) #createdAt: createdAt,
      if (owner != $none) #owner: owner,
      if (shape != $none) #shape: shape,
      if (status != null) #status: status,
      if (tags != null) #tags: tags,
      if (title != null) #title: title,
    }),
  );
  @override
  Survey $make(CopyWithData data) => Survey(
    id: data.get(#id, or: $value.id),
    createdAt: data.get(#createdAt, or: $value.createdAt),
    owner: data.get(#owner, or: $value.owner),
    shape: data.get(#shape, or: $value.shape),
    status: data.get(#status, or: $value.status),
    tags: data.get(#tags, or: $value.tags),
    title: data.get(#title, or: $value.title),
  );

  @override
  SurveyCopyWith<$R2, Survey, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SurveyCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SurveyOutputMapper extends ClassMapperBase<SurveyOutput> {
  SurveyOutputMapper._();

  static SurveyOutputMapper? _instance;
  static SurveyOutputMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyOutputMapper._());
      SurveyMapper.ensureInitialized();
      SurveyDeletedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SurveyOutput';

  static UuidValue _$id(SurveyOutput v) => v.id;
  static const Field<SurveyOutput, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<SurveyOutput> fields = const {#id: _f$id};

  @override
  final MappingHook hook = const SerializationRefused();
  static SurveyOutput _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('SurveyOutput');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SurveyOutputMappable {
  SurveyOutputCopyWith<SurveyOutput, SurveyOutput, SurveyOutput> get copyWith;
}

abstract class SurveyOutputCopyWith<$R, $In extends SurveyOutput, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({UuidValue? id});
  SurveyOutputCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class SurveyDeletedMapper extends ClassMapperBase<SurveyDeleted> {
  SurveyDeletedMapper._();

  static SurveyDeletedMapper? _instance;
  static SurveyDeletedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyDeletedMapper._());
      SurveyOutputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SurveyDeleted';

  static UuidValue _$id(SurveyDeleted v) => v.id;
  static const Field<SurveyDeleted, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<SurveyDeleted> fields = const {#id: _f$id};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static SurveyDeleted _instantiate(DecodingData data) {
    return SurveyDeleted(id: data.dec(_f$id));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SurveyDeletedMappable {
  SurveyDeletedCopyWith<SurveyDeleted, SurveyDeleted, SurveyDeleted>
  get copyWith => _SurveyDeletedCopyWithImpl<SurveyDeleted, SurveyDeleted>(
    this as SurveyDeleted,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return SurveyDeletedMapper.ensureInitialized().stringifyValue(
      this as SurveyDeleted,
    );
  }

  @override
  bool operator ==(Object other) {
    return SurveyDeletedMapper.ensureInitialized().equalsValue(
      this as SurveyDeleted,
      other,
    );
  }

  @override
  int get hashCode {
    return SurveyDeletedMapper.ensureInitialized().hashValue(
      this as SurveyDeleted,
    );
  }
}

extension SurveyDeletedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SurveyDeleted, $Out> {
  SurveyDeletedCopyWith<$R, SurveyDeleted, $Out> get $asSurveyDeleted =>
      $base.as((v, t, t2) => _SurveyDeletedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SurveyDeletedCopyWith<$R, $In extends SurveyDeleted, $Out>
    implements SurveyOutputCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? id});
  SurveyDeletedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SurveyDeletedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SurveyDeleted, $Out>
    implements SurveyDeletedCopyWith<$R, SurveyDeleted, $Out> {
  _SurveyDeletedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SurveyDeleted> $mapper =
      SurveyDeletedMapper.ensureInitialized();
  @override
  $R call({UuidValue? id}) =>
      $apply(FieldCopyWithData({if (id != null) #id: id}));
  @override
  SurveyDeleted $make(CopyWithData data) =>
      SurveyDeleted(id: data.get(#id, or: $value.id));

  @override
  SurveyDeletedCopyWith<$R2, SurveyDeleted, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SurveyDeletedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

