// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'wide16.dart';

class Wide16Mapper extends ClassMapperBase<Wide16> {
  Wide16Mapper._();

  static Wide16Mapper? _instance;
  static Wide16Mapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = Wide16Mapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Wide16';

  static int _$m00(Wide16 v) => v.m00;
  static const Field<Wide16, int> _f$m00 = Field(
    'm00',
    _$m00,
    hook: SerializationRefused(),
  );
  static int _$m01(Wide16 v) => v.m01;
  static const Field<Wide16, int> _f$m01 = Field(
    'm01',
    _$m01,
    hook: SerializationRefused(),
  );
  static int _$m02(Wide16 v) => v.m02;
  static const Field<Wide16, int> _f$m02 = Field(
    'm02',
    _$m02,
    hook: SerializationRefused(),
  );
  static int _$m03(Wide16 v) => v.m03;
  static const Field<Wide16, int> _f$m03 = Field(
    'm03',
    _$m03,
    hook: SerializationRefused(),
  );
  static int _$m04(Wide16 v) => v.m04;
  static const Field<Wide16, int> _f$m04 = Field(
    'm04',
    _$m04,
    hook: SerializationRefused(),
  );
  static int _$m05(Wide16 v) => v.m05;
  static const Field<Wide16, int> _f$m05 = Field(
    'm05',
    _$m05,
    hook: SerializationRefused(),
  );
  static int _$m06(Wide16 v) => v.m06;
  static const Field<Wide16, int> _f$m06 = Field(
    'm06',
    _$m06,
    hook: SerializationRefused(),
  );
  static int _$m07(Wide16 v) => v.m07;
  static const Field<Wide16, int> _f$m07 = Field(
    'm07',
    _$m07,
    hook: SerializationRefused(),
  );
  static int _$m08(Wide16 v) => v.m08;
  static const Field<Wide16, int> _f$m08 = Field(
    'm08',
    _$m08,
    hook: SerializationRefused(),
  );
  static int _$m09(Wide16 v) => v.m09;
  static const Field<Wide16, int> _f$m09 = Field(
    'm09',
    _$m09,
    hook: SerializationRefused(),
  );
  static int _$m10(Wide16 v) => v.m10;
  static const Field<Wide16, int> _f$m10 = Field(
    'm10',
    _$m10,
    hook: SerializationRefused(),
  );
  static int _$m11(Wide16 v) => v.m11;
  static const Field<Wide16, int> _f$m11 = Field(
    'm11',
    _$m11,
    hook: SerializationRefused(),
  );
  static int _$m12(Wide16 v) => v.m12;
  static const Field<Wide16, int> _f$m12 = Field(
    'm12',
    _$m12,
    hook: SerializationRefused(),
  );
  static int _$m13(Wide16 v) => v.m13;
  static const Field<Wide16, int> _f$m13 = Field(
    'm13',
    _$m13,
    hook: SerializationRefused(),
  );
  static int _$m14(Wide16 v) => v.m14;
  static const Field<Wide16, int> _f$m14 = Field(
    'm14',
    _$m14,
    hook: SerializationRefused(),
  );
  static int _$m15(Wide16 v) => v.m15;
  static const Field<Wide16, int> _f$m15 = Field(
    'm15',
    _$m15,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Wide16> fields = const {
    #m00: _f$m00,
    #m01: _f$m01,
    #m02: _f$m02,
    #m03: _f$m03,
    #m04: _f$m04,
    #m05: _f$m05,
    #m06: _f$m06,
    #m07: _f$m07,
    #m08: _f$m08,
    #m09: _f$m09,
    #m10: _f$m10,
    #m11: _f$m11,
    #m12: _f$m12,
    #m13: _f$m13,
    #m14: _f$m14,
    #m15: _f$m15,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Wide16 _instantiate(DecodingData data) {
    return Wide16(
      m00: data.dec(_f$m00),
      m01: data.dec(_f$m01),
      m02: data.dec(_f$m02),
      m03: data.dec(_f$m03),
      m04: data.dec(_f$m04),
      m05: data.dec(_f$m05),
      m06: data.dec(_f$m06),
      m07: data.dec(_f$m07),
      m08: data.dec(_f$m08),
      m09: data.dec(_f$m09),
      m10: data.dec(_f$m10),
      m11: data.dec(_f$m11),
      m12: data.dec(_f$m12),
      m13: data.dec(_f$m13),
      m14: data.dec(_f$m14),
      m15: data.dec(_f$m15),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin Wide16Mappable {
  Wide16CopyWith<Wide16, Wide16, Wide16> get copyWith =>
      _Wide16CopyWithImpl<Wide16, Wide16>(this as Wide16, $identity, $identity);
  @override
  String toString() {
    return Wide16Mapper.ensureInitialized().stringifyValue(this as Wide16);
  }

  @override
  bool operator ==(Object other) {
    return Wide16Mapper.ensureInitialized().equalsValue(this as Wide16, other);
  }

  @override
  int get hashCode {
    return Wide16Mapper.ensureInitialized().hashValue(this as Wide16);
  }
}

extension Wide16ValueCopy<$R, $Out> on ObjectCopyWith<$R, Wide16, $Out> {
  Wide16CopyWith<$R, Wide16, $Out> get $asWide16 =>
      $base.as((v, t, t2) => _Wide16CopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class Wide16CopyWith<$R, $In extends Wide16, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    int? m00,
    int? m01,
    int? m02,
    int? m03,
    int? m04,
    int? m05,
    int? m06,
    int? m07,
    int? m08,
    int? m09,
    int? m10,
    int? m11,
    int? m12,
    int? m13,
    int? m14,
    int? m15,
  });
  Wide16CopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _Wide16CopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Wide16, $Out>
    implements Wide16CopyWith<$R, Wide16, $Out> {
  _Wide16CopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Wide16> $mapper = Wide16Mapper.ensureInitialized();
  @override
  $R call({
    int? m00,
    int? m01,
    int? m02,
    int? m03,
    int? m04,
    int? m05,
    int? m06,
    int? m07,
    int? m08,
    int? m09,
    int? m10,
    int? m11,
    int? m12,
    int? m13,
    int? m14,
    int? m15,
  }) => $apply(
    FieldCopyWithData({
      if (m00 != null) #m00: m00,
      if (m01 != null) #m01: m01,
      if (m02 != null) #m02: m02,
      if (m03 != null) #m03: m03,
      if (m04 != null) #m04: m04,
      if (m05 != null) #m05: m05,
      if (m06 != null) #m06: m06,
      if (m07 != null) #m07: m07,
      if (m08 != null) #m08: m08,
      if (m09 != null) #m09: m09,
      if (m10 != null) #m10: m10,
      if (m11 != null) #m11: m11,
      if (m12 != null) #m12: m12,
      if (m13 != null) #m13: m13,
      if (m14 != null) #m14: m14,
      if (m15 != null) #m15: m15,
    }),
  );
  @override
  Wide16 $make(CopyWithData data) => Wide16(
    m00: data.get(#m00, or: $value.m00),
    m01: data.get(#m01, or: $value.m01),
    m02: data.get(#m02, or: $value.m02),
    m03: data.get(#m03, or: $value.m03),
    m04: data.get(#m04, or: $value.m04),
    m05: data.get(#m05, or: $value.m05),
    m06: data.get(#m06, or: $value.m06),
    m07: data.get(#m07, or: $value.m07),
    m08: data.get(#m08, or: $value.m08),
    m09: data.get(#m09, or: $value.m09),
    m10: data.get(#m10, or: $value.m10),
    m11: data.get(#m11, or: $value.m11),
    m12: data.get(#m12, or: $value.m12),
    m13: data.get(#m13, or: $value.m13),
    m14: data.get(#m14, or: $value.m14),
    m15: data.get(#m15, or: $value.m15),
  );

  @override
  Wide16CopyWith<$R2, Wide16, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _Wide16CopyWithImpl<$R2, $Out2>($value, $cast, t);
}

