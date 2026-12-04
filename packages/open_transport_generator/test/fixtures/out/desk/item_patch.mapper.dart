// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'item_patch.dart';

class ItemPatchMapper extends ClassMapperBase<ItemPatch> {
  ItemPatchMapper._();

  static ItemPatchMapper? _instance;
  static ItemPatchMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ItemPatchMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ItemPatch';

  static String? _$text(ItemPatch v) => v.text;
  static const Field<ItemPatch, String> _f$text = Field(
    'text',
    _$text,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<ItemPatch> fields = const {#text: _f$text};

  @override
  final MappingHook hook = const SerializationRefused();
  static ItemPatch _instantiate(DecodingData data) {
    return ItemPatch(text: data.dec(_f$text));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ItemPatchMappable {
  ItemPatchCopyWith<ItemPatch, ItemPatch, ItemPatch> get copyWith =>
      _ItemPatchCopyWithImpl<ItemPatch, ItemPatch>(
        this as ItemPatch,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ItemPatchMapper.ensureInitialized().stringifyValue(
      this as ItemPatch,
    );
  }

  @override
  bool operator ==(Object other) {
    return ItemPatchMapper.ensureInitialized().equalsValue(
      this as ItemPatch,
      other,
    );
  }

  @override
  int get hashCode {
    return ItemPatchMapper.ensureInitialized().hashValue(this as ItemPatch);
  }
}

extension ItemPatchValueCopy<$R, $Out> on ObjectCopyWith<$R, ItemPatch, $Out> {
  ItemPatchCopyWith<$R, ItemPatch, $Out> get $asItemPatch =>
      $base.as((v, t, t2) => _ItemPatchCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ItemPatchCopyWith<$R, $In extends ItemPatch, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? text});
  ItemPatchCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ItemPatchCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ItemPatch, $Out>
    implements ItemPatchCopyWith<$R, ItemPatch, $Out> {
  _ItemPatchCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ItemPatch> $mapper =
      ItemPatchMapper.ensureInitialized();
  @override
  $R call({Object? text = $none}) =>
      $apply(FieldCopyWithData({if (text != $none) #text: text}));
  @override
  ItemPatch $make(CopyWithData data) =>
      ItemPatch(text: data.get(#text, or: $value.text));

  @override
  ItemPatchCopyWith<$R2, ItemPatch, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ItemPatchCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

