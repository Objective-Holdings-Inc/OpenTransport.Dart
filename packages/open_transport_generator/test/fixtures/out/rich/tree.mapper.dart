// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'tree.dart';

class TreeMapper extends ClassMapperBase<Tree> {
  TreeMapper._();

  static TreeMapper? _instance;
  static TreeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = TreeMapper._());
      PageMapper.ensureInitialized();
      TreeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Tree';

  static Page<Tree> _$children(Tree v) => v.children;
  static const Field<Tree, Page<Tree>> _f$children = Field(
    'children',
    _$children,
    hook: SerializationRefused(),
  );
  static String _$label(Tree v) => v.label;
  static const Field<Tree, String> _f$label = Field(
    'label',
    _$label,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Tree> fields = const {
    #children: _f$children,
    #label: _f$label,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Tree _instantiate(DecodingData data) {
    return Tree(children: data.dec(_f$children), label: data.dec(_f$label));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin TreeMappable {
  TreeCopyWith<Tree, Tree, Tree> get copyWith =>
      _TreeCopyWithImpl<Tree, Tree>(this as Tree, $identity, $identity);
  @override
  String toString() {
    return TreeMapper.ensureInitialized().stringifyValue(this as Tree);
  }

  @override
  bool operator ==(Object other) {
    return TreeMapper.ensureInitialized().equalsValue(this as Tree, other);
  }

  @override
  int get hashCode {
    return TreeMapper.ensureInitialized().hashValue(this as Tree);
  }
}

extension TreeValueCopy<$R, $Out> on ObjectCopyWith<$R, Tree, $Out> {
  TreeCopyWith<$R, Tree, $Out> get $asTree =>
      $base.as((v, t, t2) => _TreeCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class TreeCopyWith<$R, $In extends Tree, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  PageCopyWith<$R, Page<Tree>, Page<Tree>, Tree> get children;
  $R call({Page<Tree>? children, String? label});
  TreeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _TreeCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Tree, $Out>
    implements TreeCopyWith<$R, Tree, $Out> {
  _TreeCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Tree> $mapper = TreeMapper.ensureInitialized();
  @override
  PageCopyWith<$R, Page<Tree>, Page<Tree>, Tree> get children =>
      $value.children.copyWith.$chain((v) => call(children: v));
  @override
  $R call({Page<Tree>? children, String? label}) => $apply(
    FieldCopyWithData({
      if (children != null) #children: children,
      if (label != null) #label: label,
    }),
  );
  @override
  Tree $make(CopyWithData data) => Tree(
    children: data.get(#children, or: $value.children),
    label: data.get(#label, or: $value.label),
  );

  @override
  TreeCopyWith<$R2, Tree, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _TreeCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

