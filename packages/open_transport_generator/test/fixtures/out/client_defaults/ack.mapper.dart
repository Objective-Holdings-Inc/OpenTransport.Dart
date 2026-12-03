// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'ack.dart';

class AckMapper extends ClassMapperBase<Ack> {
  AckMapper._();

  static AckMapper? _instance;
  static AckMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AckMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Ack';

  @override
  final MappableFields<Ack> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  static Ack _instantiate(DecodingData data) {
    return Ack();
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AckMappable {
  AckCopyWith<Ack, Ack, Ack> get copyWith =>
      _AckCopyWithImpl<Ack, Ack>(this as Ack, $identity, $identity);
  @override
  String toString() {
    return AckMapper.ensureInitialized().stringifyValue(this as Ack);
  }

  @override
  bool operator ==(Object other) {
    return AckMapper.ensureInitialized().equalsValue(this as Ack, other);
  }

  @override
  int get hashCode {
    return AckMapper.ensureInitialized().hashValue(this as Ack);
  }
}

extension AckValueCopy<$R, $Out> on ObjectCopyWith<$R, Ack, $Out> {
  AckCopyWith<$R, Ack, $Out> get $asAck =>
      $base.as((v, t, t2) => _AckCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AckCopyWith<$R, $In extends Ack, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  AckCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _AckCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Ack, $Out>
    implements AckCopyWith<$R, Ack, $Out> {
  _AckCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Ack> $mapper = AckMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  Ack $make(CopyWithData data) => Ack();

  @override
  AckCopyWith<$R2, Ack, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _AckCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

