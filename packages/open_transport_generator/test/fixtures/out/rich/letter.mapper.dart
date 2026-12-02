// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'letter.dart';

class LetterMapper extends ClassMapperBase<Letter> {
  LetterMapper._();

  static LetterMapper? _instance;
  static LetterMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = LetterMapper._());
      EnvelopeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Letter';

  static String _$payload(Letter v) => v.payload;
  static const Field<Letter, String> _f$payload = Field(
    'payload',
    _$payload,
    hook: SerializationRefused(),
  );
  static String _$subject(Letter v) => v.subject;
  static const Field<Letter, String> _f$subject = Field(
    'subject',
    _$subject,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Letter> fields = const {
    #payload: _f$payload,
    #subject: _f$subject,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Letter _instantiate(DecodingData data) {
    return Letter(payload: data.dec(_f$payload), subject: data.dec(_f$subject));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin LetterMappable {
  LetterCopyWith<Letter, Letter, Letter> get copyWith =>
      _LetterCopyWithImpl<Letter, Letter>(this as Letter, $identity, $identity);
  @override
  String toString() {
    return LetterMapper.ensureInitialized().stringifyValue(this as Letter);
  }

  @override
  bool operator ==(Object other) {
    return LetterMapper.ensureInitialized().equalsValue(this as Letter, other);
  }

  @override
  int get hashCode {
    return LetterMapper.ensureInitialized().hashValue(this as Letter);
  }
}

extension LetterValueCopy<$R, $Out> on ObjectCopyWith<$R, Letter, $Out> {
  LetterCopyWith<$R, Letter, $Out> get $asLetter =>
      $base.as((v, t, t2) => _LetterCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class LetterCopyWith<$R, $In extends Letter, $Out>
    implements EnvelopeCopyWith<$R, $In, $Out, String> {
  @override
  $R call({String? payload, String? subject});
  LetterCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _LetterCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Letter, $Out>
    implements LetterCopyWith<$R, Letter, $Out> {
  _LetterCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Letter> $mapper = LetterMapper.ensureInitialized();
  @override
  $R call({String? payload, String? subject}) => $apply(
    FieldCopyWithData({
      if (payload != null) #payload: payload,
      if (subject != null) #subject: subject,
    }),
  );
  @override
  Letter $make(CopyWithData data) => Letter(
    payload: data.get(#payload, or: $value.payload),
    subject: data.get(#subject, or: $value.subject),
  );

  @override
  LetterCopyWith<$R2, Letter, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _LetterCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

