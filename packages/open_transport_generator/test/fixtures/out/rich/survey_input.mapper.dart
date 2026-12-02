// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'survey_input.dart';

class SurveyDeleteMapper extends ClassMapperBase<SurveyDelete> {
  SurveyDeleteMapper._();

  static SurveyDeleteMapper? _instance;
  static SurveyDeleteMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyDeleteMapper._());
      SurveyInputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SurveyDelete';

  @override
  final MappableFields<SurveyDelete> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static SurveyDelete _instantiate(DecodingData data) {
    return SurveyDelete();
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SurveyDeleteMappable {
  SurveyDeleteCopyWith<SurveyDelete, SurveyDelete, SurveyDelete> get copyWith =>
      _SurveyDeleteCopyWithImpl<SurveyDelete, SurveyDelete>(
        this as SurveyDelete,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SurveyDeleteMapper.ensureInitialized().stringifyValue(
      this as SurveyDelete,
    );
  }

  @override
  bool operator ==(Object other) {
    return SurveyDeleteMapper.ensureInitialized().equalsValue(
      this as SurveyDelete,
      other,
    );
  }

  @override
  int get hashCode {
    return SurveyDeleteMapper.ensureInitialized().hashValue(
      this as SurveyDelete,
    );
  }
}

extension SurveyDeleteValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SurveyDelete, $Out> {
  SurveyDeleteCopyWith<$R, SurveyDelete, $Out> get $asSurveyDelete =>
      $base.as((v, t, t2) => _SurveyDeleteCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SurveyDeleteCopyWith<$R, $In extends SurveyDelete, $Out>
    implements SurveyInputCopyWith<$R, $In, $Out> {
  @override
  $R call();
  SurveyDeleteCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SurveyDeleteCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SurveyDelete, $Out>
    implements SurveyDeleteCopyWith<$R, SurveyDelete, $Out> {
  _SurveyDeleteCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SurveyDelete> $mapper =
      SurveyDeleteMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  SurveyDelete $make(CopyWithData data) => SurveyDelete();

  @override
  SurveyDeleteCopyWith<$R2, SurveyDelete, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SurveyDeleteCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SurveyInputMapper extends ClassMapperBase<SurveyInput> {
  SurveyInputMapper._();

  static SurveyInputMapper? _instance;
  static SurveyInputMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyInputMapper._());
      SurveyDeleteMapper.ensureInitialized();
      SurveyPatchMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SurveyInput';

  @override
  final MappableFields<SurveyInput> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  static SurveyInput _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('SurveyInput');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SurveyInputMappable {
  SurveyInputCopyWith<SurveyInput, SurveyInput, SurveyInput> get copyWith;
}

abstract class SurveyInputCopyWith<$R, $In extends SurveyInput, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  SurveyInputCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class SurveyPatchMapper extends ClassMapperBase<SurveyPatch> {
  SurveyPatchMapper._();

  static SurveyPatchMapper? _instance;
  static SurveyPatchMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SurveyPatchMapper._());
      SurveyInputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SurveyPatch';

  static SurveyStatus? _$status(SurveyPatch v) => v.status;
  static const Field<SurveyPatch, SurveyStatus> _f$status = Field(
    'status',
    _$status,
    hook: SerializationRefused(),
  );
  static String? _$title(SurveyPatch v) => v.title;
  static const Field<SurveyPatch, String> _f$title = Field(
    'title',
    _$title,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<SurveyPatch> fields = const {
    #status: _f$status,
    #title: _f$title,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static SurveyPatch _instantiate(DecodingData data) {
    return SurveyPatch(status: data.dec(_f$status), title: data.dec(_f$title));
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
    implements SurveyInputCopyWith<$R, $In, $Out> {
  @override
  $R call({SurveyStatus? status, String? title});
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
  $R call({Object? status = $none, Object? title = $none}) => $apply(
    FieldCopyWithData({
      if (status != $none) #status: status,
      if (title != $none) #title: title,
    }),
  );
  @override
  SurveyPatch $make(CopyWithData data) => SurveyPatch(
    status: data.get(#status, or: $value.status),
    title: data.get(#title, or: $value.title),
  );

  @override
  SurveyPatchCopyWith<$R2, SurveyPatch, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SurveyPatchCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

