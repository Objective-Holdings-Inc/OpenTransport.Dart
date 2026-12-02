// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'listing.dart';

class ListingMapper extends ClassMapperBase<Listing> {
  ListingMapper._();

  static ListingMapper? _instance;
  static ListingMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ListingMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Listing';
  @override
  Function get typeFactory =>
      <T>(f) => f<Listing<T>>();

  static List<dynamic> _$items(Listing v) => v.items;
  static dynamic _arg$items<T>(f) => f<List<T>>();
  static const Field<Listing, List<dynamic>> _f$items = Field(
    'items',
    _$items,
    arg: _arg$items,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Listing> fields = const {#items: _f$items};

  @override
  final MappingHook hook = const SerializationRefused();
  static Listing<T> _instantiate<T>(DecodingData data) {
    throw MapperException.missingConstructor('Listing');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ListingMappable<T> {
  ListingCopyWith<Listing<T>, Listing<T>, Listing<T>, T> get copyWith;
}

abstract class ListingCopyWith<$R, $In extends Listing<T>, $Out, T>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, T, ObjectCopyWith<$R, T, T>?> get items;
  $R call({List<T>? items});
  ListingCopyWith<$R2, $In, $Out2, T> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

