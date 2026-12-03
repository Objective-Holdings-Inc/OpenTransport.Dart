// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'draft.dart';

class DraftMapper extends ClassMapperBase<Draft> {
  DraftMapper._();

  static DraftMapper? _instance;
  static DraftMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DraftMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Draft';

  static bool _$active(Draft v) => v.active;
  static const Field<Draft, bool> _f$active = Field(
    'active',
    _$active,
    opt: true,
    def: false,
    hook: SerializationRefused(),
  );
  static String _$blank(Draft v) => v.blank;
  static const Field<Draft, String> _f$blank = Field(
    'blank',
    _$blank,
    opt: true,
    def: '',
    hook: SerializationRefused(),
  );
  static int? _$count(Draft v) => v.count;
  static const Field<Draft, int> _f$count = Field(
    'count',
    _$count,
    opt: true,
    def: 4,
    hook: SerializationRefused(),
  );
  static Color _$hue(Draft v) => v.hue;
  static const Field<Draft, Color> _f$hue = Field(
    'hue',
    _$hue,
    opt: true,
    def: Color.blue,
    hook: SerializationRefused(),
  );
  static String _$label(Draft v) => v.label;
  static const Field<Draft, String> _f$label = Field(
    'label',
    _$label,
    opt: true,
    def: 'none',
    hook: SerializationRefused(),
  );
  static int _$level(Draft v) => v.level;
  static const Field<Draft, int> _f$level = Field(
    'level',
    _$level,
    opt: true,
    def: 7,
    hook: SerializationRefused(),
  );
  static String _$literal(Draft v) => v.literal;
  static const Field<Draft, String> _f$literal = Field(
    'literal',
    _$literal,
    opt: true,
    def: 'say "hi" \\ \$ {x} café',
    hook: SerializationRefused(),
  );
  static String? _$note(Draft v) => v.note;
  static const Field<Draft, String> _f$note = Field(
    'note',
    _$note,
    opt: true,
    hook: SerializationRefused(),
  );
  static Int128 _$wide(Draft v) => v.wide;
  static const Field<Draft, Int128> _f$wide = Field(
    'wide',
    _$wide,
    opt: true,
    def: const Int128.fromParts(0, 0),
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Draft> fields = const {
    #active: _f$active,
    #blank: _f$blank,
    #count: _f$count,
    #hue: _f$hue,
    #label: _f$label,
    #level: _f$level,
    #literal: _f$literal,
    #note: _f$note,
    #wide: _f$wide,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Draft _instantiate(DecodingData data) {
    return Draft(
      active: data.dec(_f$active),
      blank: data.dec(_f$blank),
      count: data.dec(_f$count),
      hue: data.dec(_f$hue),
      label: data.dec(_f$label),
      level: data.dec(_f$level),
      literal: data.dec(_f$literal),
      note: data.dec(_f$note),
      wide: data.dec(_f$wide),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin DraftMappable {
  DraftCopyWith<Draft, Draft, Draft> get copyWith =>
      _DraftCopyWithImpl<Draft, Draft>(this as Draft, $identity, $identity);
  @override
  String toString() {
    return DraftMapper.ensureInitialized().stringifyValue(this as Draft);
  }

  @override
  bool operator ==(Object other) {
    return DraftMapper.ensureInitialized().equalsValue(this as Draft, other);
  }

  @override
  int get hashCode {
    return DraftMapper.ensureInitialized().hashValue(this as Draft);
  }
}

extension DraftValueCopy<$R, $Out> on ObjectCopyWith<$R, Draft, $Out> {
  DraftCopyWith<$R, Draft, $Out> get $asDraft =>
      $base.as((v, t, t2) => _DraftCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class DraftCopyWith<$R, $In extends Draft, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    bool? active,
    String? blank,
    int? count,
    Color? hue,
    String? label,
    int? level,
    String? literal,
    String? note,
    Int128? wide,
  });
  DraftCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _DraftCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Draft, $Out>
    implements DraftCopyWith<$R, Draft, $Out> {
  _DraftCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Draft> $mapper = DraftMapper.ensureInitialized();
  @override
  $R call({
    bool? active,
    String? blank,
    Object? count = $none,
    Color? hue,
    String? label,
    int? level,
    String? literal,
    Object? note = $none,
    Int128? wide,
  }) => $apply(
    FieldCopyWithData({
      if (active != null) #active: active,
      if (blank != null) #blank: blank,
      if (count != $none) #count: count,
      if (hue != null) #hue: hue,
      if (label != null) #label: label,
      if (level != null) #level: level,
      if (literal != null) #literal: literal,
      if (note != $none) #note: note,
      if (wide != null) #wide: wide,
    }),
  );
  @override
  Draft $make(CopyWithData data) => Draft(
    active: data.get(#active, or: $value.active),
    blank: data.get(#blank, or: $value.blank),
    count: data.get(#count, or: $value.count),
    hue: data.get(#hue, or: $value.hue),
    label: data.get(#label, or: $value.label),
    level: data.get(#level, or: $value.level),
    literal: data.get(#literal, or: $value.literal),
    note: data.get(#note, or: $value.note),
    wide: data.get(#wide, or: $value.wide),
  );

  @override
  DraftCopyWith<$R2, Draft, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _DraftCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

