// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'holder.dart';

class HolderMapper extends ClassMapperBase<Holder> {
  HolderMapper._();

  static HolderMapper? _instance;
  static HolderMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HolderMapper._());
      Flat5Mapper.ensureInitialized();
      LeafMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Holder';

  static Flat5 _$flat(Holder v) => v.flat;
  static const Field<Holder, Flat5> _f$flat = Field(
    'flat',
    _$flat,
    hook: SerializationRefused(),
  );
  static Leaf? _$leaf(Holder v) => v.leaf;
  static const Field<Holder, Leaf> _f$leaf = Field(
    'leaf',
    _$leaf,
    hook: SerializationRefused(),
  );
  static List<Flat5> _$rows(Holder v) => v.rows;
  static const Field<Holder, List<Flat5>> _f$rows = Field(
    'rows',
    _$rows,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Holder> fields = const {
    #flat: _f$flat,
    #leaf: _f$leaf,
    #rows: _f$rows,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Holder _instantiate(DecodingData data) {
    return Holder(
      flat: data.dec(_f$flat),
      leaf: data.dec(_f$leaf),
      rows: data.dec(_f$rows),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin HolderMappable {
  HolderCopyWith<Holder, Holder, Holder> get copyWith =>
      _HolderCopyWithImpl<Holder, Holder>(this as Holder, $identity, $identity);
  @override
  String toString() {
    return HolderMapper.ensureInitialized().stringifyValue(this as Holder);
  }

  @override
  bool operator ==(Object other) {
    return HolderMapper.ensureInitialized().equalsValue(this as Holder, other);
  }

  @override
  int get hashCode {
    return HolderMapper.ensureInitialized().hashValue(this as Holder);
  }
}

extension HolderValueCopy<$R, $Out> on ObjectCopyWith<$R, Holder, $Out> {
  HolderCopyWith<$R, Holder, $Out> get $asHolder =>
      $base.as((v, t, t2) => _HolderCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class HolderCopyWith<$R, $In extends Holder, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  Flat5CopyWith<$R, Flat5, Flat5> get flat;
  LeafCopyWith<$R, Leaf, Leaf>? get leaf;
  ListCopyWith<$R, Flat5, Flat5CopyWith<$R, Flat5, Flat5>> get rows;
  $R call({Flat5? flat, Leaf? leaf, List<Flat5>? rows});
  HolderCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _HolderCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Holder, $Out>
    implements HolderCopyWith<$R, Holder, $Out> {
  _HolderCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Holder> $mapper = HolderMapper.ensureInitialized();
  @override
  Flat5CopyWith<$R, Flat5, Flat5> get flat =>
      $value.flat.copyWith.$chain((v) => call(flat: v));
  @override
  LeafCopyWith<$R, Leaf, Leaf>? get leaf =>
      $value.leaf?.copyWith.$chain((v) => call(leaf: v));
  @override
  ListCopyWith<$R, Flat5, Flat5CopyWith<$R, Flat5, Flat5>> get rows =>
      ListCopyWith(
        $value.rows,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(rows: v),
      );
  @override
  $R call({Flat5? flat, Object? leaf = $none, List<Flat5>? rows}) => $apply(
    FieldCopyWithData({
      if (flat != null) #flat: flat,
      if (leaf != $none) #leaf: leaf,
      if (rows != null) #rows: rows,
    }),
  );
  @override
  Holder $make(CopyWithData data) => Holder(
    flat: data.get(#flat, or: $value.flat),
    leaf: data.get(#leaf, or: $value.leaf),
    rows: data.get(#rows, or: $value.rows),
  );

  @override
  HolderCopyWith<$R2, Holder, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _HolderCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

