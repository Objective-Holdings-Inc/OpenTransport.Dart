// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'shape.dart';

class CircleMapper extends ClassMapperBase<Circle> {
  CircleMapper._();

  static CircleMapper? _instance;
  static CircleMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = CircleMapper._());
      ShapeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Circle';

  static String? _$label(Circle v) => v.label;
  static const Field<Circle, String> _f$label = Field(
    'label',
    _$label,
    hook: SerializationRefused(),
  );
  static int _$radius(Circle v) => v.radius;
  static const Field<Circle, int> _f$radius = Field(
    'radius',
    _$radius,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Circle> fields = const {
    #label: _f$label,
    #radius: _f$radius,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Circle _instantiate(DecodingData data) {
    return Circle(label: data.dec(_f$label), radius: data.dec(_f$radius));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin CircleMappable {
  CircleCopyWith<Circle, Circle, Circle> get copyWith =>
      _CircleCopyWithImpl<Circle, Circle>(this as Circle, $identity, $identity);
  @override
  String toString() {
    return CircleMapper.ensureInitialized().stringifyValue(this as Circle);
  }

  @override
  bool operator ==(Object other) {
    return CircleMapper.ensureInitialized().equalsValue(this as Circle, other);
  }

  @override
  int get hashCode {
    return CircleMapper.ensureInitialized().hashValue(this as Circle);
  }
}

extension CircleValueCopy<$R, $Out> on ObjectCopyWith<$R, Circle, $Out> {
  CircleCopyWith<$R, Circle, $Out> get $asCircle =>
      $base.as((v, t, t2) => _CircleCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class CircleCopyWith<$R, $In extends Circle, $Out>
    implements ShapeCopyWith<$R, $In, $Out> {
  @override
  $R call({String? label, int? radius});
  CircleCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _CircleCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Circle, $Out>
    implements CircleCopyWith<$R, Circle, $Out> {
  _CircleCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Circle> $mapper = CircleMapper.ensureInitialized();
  @override
  $R call({Object? label = $none, int? radius}) => $apply(
    FieldCopyWithData({
      if (label != $none) #label: label,
      if (radius != null) #radius: radius,
    }),
  );
  @override
  Circle $make(CopyWithData data) => Circle(
    label: data.get(#label, or: $value.label),
    radius: data.get(#radius, or: $value.radius),
  );

  @override
  CircleCopyWith<$R2, Circle, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _CircleCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ShapeMapper extends ClassMapperBase<Shape> {
  ShapeMapper._();

  static ShapeMapper? _instance;
  static ShapeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ShapeMapper._());
      CircleMapper.ensureInitialized();
      SquareMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Shape';

  @override
  final MappableFields<Shape> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  static Shape _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Shape');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ShapeMappable {
  ShapeCopyWith<Shape, Shape, Shape> get copyWith;
}

abstract class ShapeCopyWith<$R, $In extends Shape, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  ShapeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class SquareMapper extends ClassMapperBase<Square> {
  SquareMapper._();

  static SquareMapper? _instance;
  static SquareMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SquareMapper._());
      ShapeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Square';

  static int _$side(Square v) => v.side;
  static const Field<Square, int> _f$side = Field(
    'side',
    _$side,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Square> fields = const {#side: _f$side};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Square _instantiate(DecodingData data) {
    return Square(side: data.dec(_f$side));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin SquareMappable {
  SquareCopyWith<Square, Square, Square> get copyWith =>
      _SquareCopyWithImpl<Square, Square>(this as Square, $identity, $identity);
  @override
  String toString() {
    return SquareMapper.ensureInitialized().stringifyValue(this as Square);
  }

  @override
  bool operator ==(Object other) {
    return SquareMapper.ensureInitialized().equalsValue(this as Square, other);
  }

  @override
  int get hashCode {
    return SquareMapper.ensureInitialized().hashValue(this as Square);
  }
}

extension SquareValueCopy<$R, $Out> on ObjectCopyWith<$R, Square, $Out> {
  SquareCopyWith<$R, Square, $Out> get $asSquare =>
      $base.as((v, t, t2) => _SquareCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SquareCopyWith<$R, $In extends Square, $Out>
    implements ShapeCopyWith<$R, $In, $Out> {
  @override
  $R call({int? side});
  SquareCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SquareCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Square, $Out>
    implements SquareCopyWith<$R, Square, $Out> {
  _SquareCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Square> $mapper = SquareMapper.ensureInitialized();
  @override
  $R call({int? side}) =>
      $apply(FieldCopyWithData({if (side != null) #side: side}));
  @override
  Square $make(CopyWithData data) =>
      Square(side: data.get(#side, or: $value.side));

  @override
  SquareCopyWith<$R2, Square, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SquareCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

