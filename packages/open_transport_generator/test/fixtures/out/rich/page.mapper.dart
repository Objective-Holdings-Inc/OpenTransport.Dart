// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'page.dart';

class PageMapper extends ClassMapperBase<Page> {
  PageMapper._();

  static PageMapper? _instance;
  static PageMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PageMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Page';
  @override
  Function get typeFactory =>
      <T>(f) => f<Page<T>>();

  static List<dynamic> _$items(Page v) => v.items;
  static dynamic _arg$items<T>(f) => f<List<T>>();
  static const Field<Page, List<dynamic>> _f$items = Field(
    'items',
    _$items,
    arg: _arg$items,
    hook: SerializationRefused(),
  );
  static String? _$next(Page v) => v.next;
  static const Field<Page, String> _f$next = Field(
    'next',
    _$next,
    hook: SerializationRefused(),
  );
  static int _$total(Page v) => v.total;
  static const Field<Page, int> _f$total = Field(
    'total',
    _$total,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Page> fields = const {
    #items: _f$items,
    #next: _f$next,
    #total: _f$total,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Page<T> _instantiate<T>(DecodingData data) {
    return Page(
      items: data.dec(_f$items),
      next: data.dec(_f$next),
      total: data.dec(_f$total),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin PageMappable<T> {
  PageCopyWith<Page<T>, Page<T>, Page<T>, T> get copyWith =>
      _PageCopyWithImpl<Page<T>, Page<T>, T>(
        this as Page<T>,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return PageMapper.ensureInitialized().stringifyValue(this as Page<T>);
  }

  @override
  bool operator ==(Object other) {
    return PageMapper.ensureInitialized().equalsValue(this as Page<T>, other);
  }

  @override
  int get hashCode {
    return PageMapper.ensureInitialized().hashValue(this as Page<T>);
  }
}

extension PageValueCopy<$R, $Out, T> on ObjectCopyWith<$R, Page<T>, $Out> {
  PageCopyWith<$R, Page<T>, $Out, T> get $asPage =>
      $base.as((v, t, t2) => _PageCopyWithImpl<$R, $Out, T>(v, t, t2));
}

abstract class PageCopyWith<$R, $In extends Page<T>, $Out, T>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, T, ObjectCopyWith<$R, T, T>?> get items;
  $R call({List<T>? items, String? next, int? total});
  PageCopyWith<$R2, $In, $Out2, T> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _PageCopyWithImpl<$R, $Out, T>
    extends ClassCopyWithBase<$R, Page<T>, $Out>
    implements PageCopyWith<$R, Page<T>, $Out, T> {
  _PageCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Page> $mapper = PageMapper.ensureInitialized();
  @override
  ListCopyWith<$R, T, ObjectCopyWith<$R, T, T>?> get items => ListCopyWith(
    $value.items,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(items: v),
  );
  @override
  $R call({List<T>? items, Object? next = $none, int? total}) => $apply(
    FieldCopyWithData({
      if (items != null) #items: items,
      if (next != $none) #next: next,
      if (total != null) #total: total,
    }),
  );
  @override
  Page<T> $make(CopyWithData data) => Page(
    items: data.get(#items, or: $value.items),
    next: data.get(#next, or: $value.next),
    total: data.get(#total, or: $value.total),
  );

  @override
  PageCopyWith<$R2, Page<T>, $Out2, T> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _PageCopyWithImpl<$R2, $Out2, T>($value, $cast, t);
}

