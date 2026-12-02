// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'envelope.dart';

class EnvelopeMapper extends ClassMapperBase<Envelope> {
  EnvelopeMapper._();

  static EnvelopeMapper? _instance;
  static EnvelopeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EnvelopeMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Envelope';
  @override
  Function get typeFactory =>
      <T>(f) => f<Envelope<T>>();

  static dynamic _$payload(Envelope v) => v.payload;
  static dynamic _arg$payload<T>(f) => f<T>();
  static const Field<Envelope, dynamic> _f$payload = Field(
    'payload',
    _$payload,
    arg: _arg$payload,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Envelope> fields = const {#payload: _f$payload};

  @override
  final MappingHook hook = const SerializationRefused();
  static Envelope<T> _instantiate<T>(DecodingData data) {
    throw MapperException.missingConstructor('Envelope');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin EnvelopeMappable<T> {
  EnvelopeCopyWith<Envelope<T>, Envelope<T>, Envelope<T>, T> get copyWith;
}

abstract class EnvelopeCopyWith<$R, $In extends Envelope<T>, $Out, T>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({T? payload});
  EnvelopeCopyWith<$R2, $In, $Out2, T> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

