// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'note.dart';

class NoteMapper extends ClassMapperBase<Note> {
  NoteMapper._();

  static NoteMapper? _instance;
  static NoteMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = NoteMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Note';

  static UuidValue _$author(Note v) => v.author;
  static const Field<Note, UuidValue> _f$author = Field(
    'author',
    _$author,
    hook: SerializationRefused(),
  );
  static Level _$level(Note v) => v.level;
  static const Field<Note, Level> _f$level = Field(
    'level',
    _$level,
    hook: SerializationRefused(),
  );
  static String _$text(Note v) => v.text;
  static const Field<Note, String> _f$text = Field(
    'text',
    _$text,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Note> fields = const {
    #author: _f$author,
    #level: _f$level,
    #text: _f$text,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Note _instantiate(DecodingData data) {
    return Note(
      author: data.dec(_f$author),
      level: data.dec(_f$level),
      text: data.dec(_f$text),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin NoteMappable {
  NoteCopyWith<Note, Note, Note> get copyWith =>
      _NoteCopyWithImpl<Note, Note>(this as Note, $identity, $identity);
  @override
  String toString() {
    return NoteMapper.ensureInitialized().stringifyValue(this as Note);
  }

  @override
  bool operator ==(Object other) {
    return NoteMapper.ensureInitialized().equalsValue(this as Note, other);
  }

  @override
  int get hashCode {
    return NoteMapper.ensureInitialized().hashValue(this as Note);
  }
}

extension NoteValueCopy<$R, $Out> on ObjectCopyWith<$R, Note, $Out> {
  NoteCopyWith<$R, Note, $Out> get $asNote =>
      $base.as((v, t, t2) => _NoteCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class NoteCopyWith<$R, $In extends Note, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({UuidValue? author, Level? level, String? text});
  NoteCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _NoteCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Note, $Out>
    implements NoteCopyWith<$R, Note, $Out> {
  _NoteCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Note> $mapper = NoteMapper.ensureInitialized();
  @override
  $R call({UuidValue? author, Level? level, String? text}) => $apply(
    FieldCopyWithData({
      if (author != null) #author: author,
      if (level != null) #level: level,
      if (text != null) #text: text,
    }),
  );
  @override
  Note $make(CopyWithData data) => Note(
    author: data.get(#author, or: $value.author),
    level: data.get(#level, or: $value.level),
    text: data.get(#text, or: $value.text),
  );

  @override
  NoteCopyWith<$R2, Note, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _NoteCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

