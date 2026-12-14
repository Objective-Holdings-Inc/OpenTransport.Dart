// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'wrapper.dart';

class WrapperMapper extends ClassMapperBase<Wrapper> {
  WrapperMapper._();

  static WrapperMapper? _instance;
  static WrapperMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WrapperMapper._());
      PairMapper.ensureInitialized();
      PageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Wrapper';
  @override
  Function get typeFactory =>
      <T>(f) => f<Wrapper<T>>();

  static Pair<String, dynamic> _$inner(Wrapper v) => v.inner;
  static dynamic _arg$inner<T>(f) => f<Pair<String, T>>();
  static const Field<Wrapper, Pair<String, dynamic>> _f$inner = Field(
    'inner',
    _$inner,
    arg: _arg$inner,
    hook: SerializationRefused(),
  );
  static List<Page<dynamic>> _$many(Wrapper v) => v.many;
  static dynamic _arg$many<T>(f) => f<List<Page<T>>>();
  static const Field<Wrapper, List<Page<dynamic>>> _f$many = Field(
    'many',
    _$many,
    arg: _arg$many,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Wrapper> fields = const {
    #inner: _f$inner,
    #many: _f$many,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Wrapper<T> _instantiate<T>(DecodingData data) {
    return Wrapper(inner: data.dec(_f$inner), many: data.dec(_f$many));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin WrapperMappable<T> {
  WrapperCopyWith<Wrapper<T>, Wrapper<T>, Wrapper<T>, T> get copyWith =>
      _WrapperCopyWithImpl<Wrapper<T>, Wrapper<T>, T>(
        this as Wrapper<T>,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return WrapperMapper.ensureInitialized().stringifyValue(this as Wrapper<T>);
  }

  @override
  bool operator ==(Object other) {
    return WrapperMapper.ensureInitialized().equalsValue(
      this as Wrapper<T>,
      other,
    );
  }

  @override
  int get hashCode {
    return WrapperMapper.ensureInitialized().hashValue(this as Wrapper<T>);
  }
}

extension WrapperValueCopy<$R, $Out, T>
    on ObjectCopyWith<$R, Wrapper<T>, $Out> {
  WrapperCopyWith<$R, Wrapper<T>, $Out, T> get $asWrapper =>
      $base.as((v, t, t2) => _WrapperCopyWithImpl<$R, $Out, T>(v, t, t2));
}

abstract class WrapperCopyWith<$R, $In extends Wrapper<T>, $Out, T>
    implements ClassCopyWith<$R, $In, $Out> {
  PairCopyWith<$R, Pair<String, T>, Pair<String, T>, String, T> get inner;
  ListCopyWith<$R, Page<T>, PageCopyWith<$R, Page<T>, Page<T>, T>> get many;
  $R call({Pair<String, T>? inner, List<Page<T>>? many});
  WrapperCopyWith<$R2, $In, $Out2, T> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _WrapperCopyWithImpl<$R, $Out, T>
    extends ClassCopyWithBase<$R, Wrapper<T>, $Out>
    implements WrapperCopyWith<$R, Wrapper<T>, $Out, T> {
  _WrapperCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Wrapper> $mapper =
      WrapperMapper.ensureInitialized();
  @override
  PairCopyWith<$R, Pair<String, T>, Pair<String, T>, String, T> get inner =>
      $value.inner.copyWith.$chain((v) => call(inner: v));
  @override
  ListCopyWith<$R, Page<T>, PageCopyWith<$R, Page<T>, Page<T>, T>> get many =>
      ListCopyWith(
        $value.many,
        (v, t) => v.copyWith.$chain(t),
        (v) => call(many: v),
      );
  @override
  $R call({Pair<String, T>? inner, List<Page<T>>? many}) => $apply(
    FieldCopyWithData({
      if (inner != null) #inner: inner,
      if (many != null) #many: many,
    }),
  );
  @override
  Wrapper<T> $make(CopyWithData data) => Wrapper(
    inner: data.get(#inner, or: $value.inner),
    many: data.get(#many, or: $value.many),
  );

  @override
  WrapperCopyWith<$R2, Wrapper<T>, $Out2, T> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _WrapperCopyWithImpl<$R2, $Out2, T>($value, $cast, t);
}

