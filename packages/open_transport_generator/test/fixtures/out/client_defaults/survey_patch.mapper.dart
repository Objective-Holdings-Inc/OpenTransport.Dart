// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'survey_patch.dart';

class SurveyPatchMapper extends ClassMapperBase<SurveyPatch> {
  SurveyPatchMapper._();

  static SurveyPatchMapper? _instance;
  static SurveyPatchMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyPatchMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'SurveyPatch';

  static String _$note(SurveyPatch v) => v.note;
  static const Field<SurveyPatch, String> _f$note = Field(
    'note',
    _$note,
    opt: true,
    def: 'keep',
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<SurveyPatch> fields = const {#note: _f$note};

  @override
  final MappingHook hook = const SerializationRefused();
  static SurveyPatch _instantiate(DecodingData data) {
    return SurveyPatch(note: data.dec(_f$note));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SurveyPatchMappable {
  SurveyPatchCopyWith<SurveyPatch, SurveyPatch, SurveyPatch> get copyWith =>
      _SurveyPatchCopyWithImpl<SurveyPatch, SurveyPatch>(
        this as SurveyPatch,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SurveyPatchMapper.ensureInitialized().stringifyValue(
      this as SurveyPatch,
    );
  }

  @override
  bool operator ==(Object other) {
    return SurveyPatchMapper.ensureInitialized().equalsValue(
      this as SurveyPatch,
      other,
    );
  }

  @override
  int get hashCode {
    return SurveyPatchMapper.ensureInitialized().hashValue(this as SurveyPatch);
  }
}

extension SurveyPatchValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SurveyPatch, $Out> {
  SurveyPatchCopyWith<$R, SurveyPatch, $Out> get $asSurveyPatch =>
      $base.as((v, t, t2) => _SurveyPatchCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SurveyPatchCopyWith<$R, $In extends SurveyPatch, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? note});
  SurveyPatchCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SurveyPatchCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SurveyPatch, $Out>
    implements SurveyPatchCopyWith<$R, SurveyPatch, $Out> {
  _SurveyPatchCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SurveyPatch> $mapper =
      SurveyPatchMapper.ensureInitialized();
  @override
  $R call({String? note}) =>
      $apply(FieldCopyWithData({if (note != null) #note: note}));
  @override
  SurveyPatch $make(CopyWithData data) =>
      SurveyPatch(note: data.get(#note, or: $value.note));

  @override
  SurveyPatchCopyWith<$R2, SurveyPatch, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SurveyPatchCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

