// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'names.dart';

class NamesMapper extends ClassMapperBase<Names> {
  NamesMapper._();

  static NamesMapper? _instance;
  static NamesMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = NamesMapper._());
      ListingMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Names';

  static List<String> _$items(Names v) => v.items;
  static const Field<Names, List<String>> _f$items = Field(
    'items',
    _$items,
    hook: SerializationRefused(),
  );
  static List<UuidValue> _$tags(Names v) => v.tags;
  static const Field<Names, List<UuidValue>> _f$tags = Field(
    'tags',
    _$tags,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Names> fields = const {#items: _f$items, #tags: _f$tags};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Names _instantiate(DecodingData data) {
    return Names(items: data.dec(_f$items), tags: data.dec(_f$tags));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin NamesMappable {
  NamesCopyWith<Names, Names, Names> get copyWith =>
      _NamesCopyWithImpl<Names, Names>(this as Names, $identity, $identity);
  @override
  String toString() {
    return NamesMapper.ensureInitialized().stringifyValue(this as Names);
  }

  @override
  bool operator ==(Object other) {
    return NamesMapper.ensureInitialized().equalsValue(this as Names, other);
  }

  @override
  int get hashCode {
    return NamesMapper.ensureInitialized().hashValue(this as Names);
  }
}

extension NamesValueCopy<$R, $Out> on ObjectCopyWith<$R, Names, $Out> {
  NamesCopyWith<$R, Names, $Out> get $asNames =>
      $base.as((v, t, t2) => _NamesCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class NamesCopyWith<$R, $In extends Names, $Out>
    implements ListingCopyWith<$R, $In, $Out, String> {
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get items;
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>>
  get tags;
  @override
  $R call({List<String>? items, List<UuidValue>? tags});
  NamesCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _NamesCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Names, $Out>
    implements NamesCopyWith<$R, Names, $Out> {
  _NamesCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Names> $mapper = NamesMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get items =>
      ListCopyWith(
        $value.items,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(items: v),
      );
  @override
  ListCopyWith<$R, UuidValue, ObjectCopyWith<$R, UuidValue, UuidValue>>
  get tags => ListCopyWith(
    $value.tags,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(tags: v),
  );
  @override
  $R call({List<String>? items, List<UuidValue>? tags}) => $apply(
    FieldCopyWithData({
      if (items != null) #items: items,
      if (tags != null) #tags: tags,
    }),
  );
  @override
  Names $make(CopyWithData data) => Names(
    items: data.get(#items, or: $value.items),
    tags: data.get(#tags, or: $value.tags),
  );

  @override
  NamesCopyWith<$R2, Names, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _NamesCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

