// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'empty.dart';

class EmptyMapper extends ClassMapperBase<Empty> {
  EmptyMapper._();

  static EmptyMapper? _instance;
  static EmptyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EmptyMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Empty';

  @override
  final MappableFields<Empty> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  static Empty _instantiate(DecodingData data) {
    return Empty();
  }

  @override
  final Function instantiate = _instantiate;
}

mixin EmptyMappable {
  EmptyCopyWith<Empty, Empty, Empty> get copyWith =>
      _EmptyCopyWithImpl<Empty, Empty>(this as Empty, $identity, $identity);
  @override
  String toString() {
    return EmptyMapper.ensureInitialized().stringifyValue(this as Empty);
  }

  @override
  bool operator ==(Object other) {
    return EmptyMapper.ensureInitialized().equalsValue(this as Empty, other);
  }

  @override
  int get hashCode {
    return EmptyMapper.ensureInitialized().hashValue(this as Empty);
  }
}

extension EmptyValueCopy<$R, $Out> on ObjectCopyWith<$R, Empty, $Out> {
  EmptyCopyWith<$R, Empty, $Out> get $asEmpty =>
      $base.as((v, t, t2) => _EmptyCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class EmptyCopyWith<$R, $In extends Empty, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  EmptyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _EmptyCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Empty, $Out>
    implements EmptyCopyWith<$R, Empty, $Out> {
  _EmptyCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Empty> $mapper = EmptyMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  Empty $make(CopyWithData data) => Empty();

  @override
  EmptyCopyWith<$R2, Empty, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _EmptyCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

