// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'link.dart';

class LinkMapper extends ClassMapperBase<Link> {
  LinkMapper._();

  static LinkMapper? _instance;
  static LinkMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = LinkMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Link';

  static String _$label(Link v) => v.label;
  static const Field<Link, String> _f$label = Field(
    'label',
    _$label,
    hook: SerializationRefused(),
  );
  static UriValue? _$mirror(Link v) => v.mirror;
  static const Field<Link, UriValue> _f$mirror = Field(
    'mirror',
    _$mirror,
    hook: SerializationRefused(),
  );
  static UriValue _$target(Link v) => v.target;
  static const Field<Link, UriValue> _f$target = Field(
    'target',
    _$target,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Link> fields = const {
    #label: _f$label,
    #mirror: _f$mirror,
    #target: _f$target,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Link _instantiate(DecodingData data) {
    return Link(
      label: data.dec(_f$label),
      mirror: data.dec(_f$mirror),
      target: data.dec(_f$target),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin LinkMappable {
  LinkCopyWith<Link, Link, Link> get copyWith =>
      _LinkCopyWithImpl<Link, Link>(this as Link, $identity, $identity);
  @override
  String toString() {
    return LinkMapper.ensureInitialized().stringifyValue(this as Link);
  }

  @override
  bool operator ==(Object other) {
    return LinkMapper.ensureInitialized().equalsValue(this as Link, other);
  }

  @override
  int get hashCode {
    return LinkMapper.ensureInitialized().hashValue(this as Link);
  }
}

extension LinkValueCopy<$R, $Out> on ObjectCopyWith<$R, Link, $Out> {
  LinkCopyWith<$R, Link, $Out> get $asLink =>
      $base.as((v, t, t2) => _LinkCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class LinkCopyWith<$R, $In extends Link, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? label, UriValue? mirror, UriValue? target});
  LinkCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _LinkCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Link, $Out>
    implements LinkCopyWith<$R, Link, $Out> {
  _LinkCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Link> $mapper = LinkMapper.ensureInitialized();
  @override
  $R call({String? label, Object? mirror = $none, UriValue? target}) => $apply(
    FieldCopyWithData({
      if (label != null) #label: label,
      if (mirror != $none) #mirror: mirror,
      if (target != null) #target: target,
    }),
  );
  @override
  Link $make(CopyWithData data) => Link(
    label: data.get(#label, or: $value.label),
    mirror: data.get(#mirror, or: $value.mirror),
    target: data.get(#target, or: $value.target),
  );

  @override
  LinkCopyWith<$R2, Link, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _LinkCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

