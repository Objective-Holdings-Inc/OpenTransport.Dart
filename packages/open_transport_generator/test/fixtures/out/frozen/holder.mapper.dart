// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'holder.dart';

class HolderMapper extends ClassMapperBase<Holder> {
  HolderMapper._();

  static HolderMapper? _instance;
  static HolderMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HolderMapper._());
      EnvelopeMapper.ensureInitialized();
      InnerMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Holder';

  static Inner _$payload(Holder v) => v.payload;
  static const Field<Holder, Inner> _f$payload = Field(
    'payload',
    _$payload,
    hook: SerializationRefused(),
  );
  static String _$note(Holder v) => v.note;
  static const Field<Holder, String> _f$note = Field(
    'note',
    _$note,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Holder> fields = const {
    #payload: _f$payload,
    #note: _f$note,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Holder _instantiate(DecodingData data) {
    return Holder(payload: data.dec(_f$payload), note: data.dec(_f$note));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin HolderMappable {
  HolderCopyWith<Holder, Holder, Holder> get copyWith =>
      _HolderCopyWithImpl<Holder, Holder>(this as Holder, $identity, $identity);
  @override
  String toString() {
    return HolderMapper.ensureInitialized().stringifyValue(this as Holder);
  }

  @override
  bool operator ==(Object other) {
    return HolderMapper.ensureInitialized().equalsValue(this as Holder, other);
  }

  @override
  int get hashCode {
    return HolderMapper.ensureInitialized().hashValue(this as Holder);
  }
}

extension HolderValueCopy<$R, $Out> on ObjectCopyWith<$R, Holder, $Out> {
  HolderCopyWith<$R, Holder, $Out> get $asHolder =>
      $base.as((v, t, t2) => _HolderCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class HolderCopyWith<$R, $In extends Holder, $Out>
    implements EnvelopeCopyWith<$R, $In, $Out, Inner> {
  @override
  InnerCopyWith<$R, Inner, Inner> get payload;
  @override
  $R call({Inner? payload, String? note});
  HolderCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _HolderCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Holder, $Out>
    implements HolderCopyWith<$R, Holder, $Out> {
  _HolderCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Holder> $mapper = HolderMapper.ensureInitialized();
  @override
  InnerCopyWith<$R, Inner, Inner> get payload =>
      ($value.payload as Inner).copyWith.$chain((v) => call(payload: v));
  @override
  $R call({Inner? payload, String? note}) => $apply(
    FieldCopyWithData({
      if (payload != null) #payload: payload,
      if (note != null) #note: note,
    }),
  );
  @override
  Holder $make(CopyWithData data) => Holder(
    payload: data.get(#payload, or: $value.payload),
    note: data.get(#note, or: $value.note),
  );

  @override
  HolderCopyWith<$R2, Holder, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _HolderCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

