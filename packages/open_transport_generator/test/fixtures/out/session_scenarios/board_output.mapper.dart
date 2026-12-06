// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'board_output.dart';

class BoardMapper extends ClassMapperBase<Board> {
  BoardMapper._();

  static BoardMapper? _instance;
  static BoardMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardMapper._());
      BoardOutputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Board';

  static UuidValue _$id(Board v) => v.id;
  static const Field<Board, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$title(Board v) => v.title;
  static const Field<Board, String> _f$title = Field(
    'title',
    _$title,
    hook: SerializationRefused(),
  );
  static int _$votes(Board v) => v.votes;
  static const Field<Board, int> _f$votes = Field(
    'votes',
    _$votes,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Board> fields = const {
    #id: _f$id,
    #title: _f$title,
    #votes: _f$votes,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Board _instantiate(DecodingData data) {
    return Board(
      id: data.dec(_f$id),
      title: data.dec(_f$title),
      votes: data.dec(_f$votes),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardMappable {
  BoardCopyWith<Board, Board, Board> get copyWith =>
      _BoardCopyWithImpl<Board, Board>(this as Board, $identity, $identity);
  @override
  String toString() {
    return BoardMapper.ensureInitialized().stringifyValue(this as Board);
  }

  @override
  bool operator ==(Object other) {
    return BoardMapper.ensureInitialized().equalsValue(this as Board, other);
  }

  @override
  int get hashCode {
    return BoardMapper.ensureInitialized().hashValue(this as Board);
  }
}

extension BoardValueCopy<$R, $Out> on ObjectCopyWith<$R, Board, $Out> {
  BoardCopyWith<$R, Board, $Out> get $asBoard =>
      $base.as((v, t, t2) => _BoardCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoardCopyWith<$R, $In extends Board, $Out>
    implements BoardOutputCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? id, String? title, int? votes});
  BoardCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoardCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Board, $Out>
    implements BoardCopyWith<$R, Board, $Out> {
  _BoardCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Board> $mapper = BoardMapper.ensureInitialized();
  @override
  $R call({UuidValue? id, String? title, int? votes}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (title != null) #title: title,
      if (votes != null) #votes: votes,
    }),
  );
  @override
  Board $make(CopyWithData data) => Board(
    id: data.get(#id, or: $value.id),
    title: data.get(#title, or: $value.title),
    votes: data.get(#votes, or: $value.votes),
  );

  @override
  BoardCopyWith<$R2, Board, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _BoardCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class BoardOutputMapper extends ClassMapperBase<BoardOutput> {
  BoardOutputMapper._();

  static BoardOutputMapper? _instance;
  static BoardOutputMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardOutputMapper._());
      BoardMapper.ensureInitialized();
      BoardDeletedMapper.ensureInitialized();
      BoardRejectedMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardOutput';

  static UuidValue _$id(BoardOutput v) => v.id;
  static const Field<BoardOutput, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<BoardOutput> fields = const {#id: _f$id};

  @override
  final MappingHook hook = const SerializationRefused();
  static BoardOutput _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('BoardOutput');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardOutputMappable {
  BoardOutputCopyWith<BoardOutput, BoardOutput, BoardOutput> get copyWith;
}

abstract class BoardOutputCopyWith<$R, $In extends BoardOutput, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({UuidValue? id});
  BoardOutputCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class BoardDeletedMapper extends ClassMapperBase<BoardDeleted> {
  BoardDeletedMapper._();

  static BoardDeletedMapper? _instance;
  static BoardDeletedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardDeletedMapper._());
      BoardOutputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardDeleted';

  static UuidValue _$id(BoardDeleted v) => v.id;
  static const Field<BoardDeleted, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<BoardDeleted> fields = const {#id: _f$id};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static BoardDeleted _instantiate(DecodingData data) {
    return BoardDeleted(id: data.dec(_f$id));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardDeletedMappable {
  BoardDeletedCopyWith<BoardDeleted, BoardDeleted, BoardDeleted> get copyWith =>
      _BoardDeletedCopyWithImpl<BoardDeleted, BoardDeleted>(
        this as BoardDeleted,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoardDeletedMapper.ensureInitialized().stringifyValue(
      this as BoardDeleted,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoardDeletedMapper.ensureInitialized().equalsValue(
      this as BoardDeleted,
      other,
    );
  }

  @override
  int get hashCode {
    return BoardDeletedMapper.ensureInitialized().hashValue(
      this as BoardDeleted,
    );
  }
}

extension BoardDeletedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoardDeleted, $Out> {
  BoardDeletedCopyWith<$R, BoardDeleted, $Out> get $asBoardDeleted =>
      $base.as((v, t, t2) => _BoardDeletedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoardDeletedCopyWith<$R, $In extends BoardDeleted, $Out>
    implements BoardOutputCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? id});
  BoardDeletedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoardDeletedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoardDeleted, $Out>
    implements BoardDeletedCopyWith<$R, BoardDeleted, $Out> {
  _BoardDeletedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoardDeleted> $mapper =
      BoardDeletedMapper.ensureInitialized();
  @override
  $R call({UuidValue? id}) =>
      $apply(FieldCopyWithData({if (id != null) #id: id}));
  @override
  BoardDeleted $make(CopyWithData data) =>
      BoardDeleted(id: data.get(#id, or: $value.id));

  @override
  BoardDeletedCopyWith<$R2, BoardDeleted, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoardDeletedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class BoardRejectedMapper extends ClassMapperBase<BoardRejected> {
  BoardRejectedMapper._();

  static BoardRejectedMapper? _instance;
  static BoardRejectedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardRejectedMapper._());
      BoardOutputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardRejected';

  static UuidValue _$id(BoardRejected v) => v.id;
  static const Field<BoardRejected, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static String _$reason(BoardRejected v) => v.reason;
  static const Field<BoardRejected, String> _f$reason = Field(
    'reason',
    _$reason,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<BoardRejected> fields = const {
    #id: _f$id,
    #reason: _f$reason,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static BoardRejected _instantiate(DecodingData data) {
    return BoardRejected(id: data.dec(_f$id), reason: data.dec(_f$reason));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardRejectedMappable {
  BoardRejectedCopyWith<BoardRejected, BoardRejected, BoardRejected>
  get copyWith => _BoardRejectedCopyWithImpl<BoardRejected, BoardRejected>(
    this as BoardRejected,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return BoardRejectedMapper.ensureInitialized().stringifyValue(
      this as BoardRejected,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoardRejectedMapper.ensureInitialized().equalsValue(
      this as BoardRejected,
      other,
    );
  }

  @override
  int get hashCode {
    return BoardRejectedMapper.ensureInitialized().hashValue(
      this as BoardRejected,
    );
  }
}

extension BoardRejectedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoardRejected, $Out> {
  BoardRejectedCopyWith<$R, BoardRejected, $Out> get $asBoardRejected =>
      $base.as((v, t, t2) => _BoardRejectedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoardRejectedCopyWith<$R, $In extends BoardRejected, $Out>
    implements BoardOutputCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? id, String? reason});
  BoardRejectedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoardRejectedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoardRejected, $Out>
    implements BoardRejectedCopyWith<$R, BoardRejected, $Out> {
  _BoardRejectedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoardRejected> $mapper =
      BoardRejectedMapper.ensureInitialized();
  @override
  $R call({UuidValue? id, String? reason}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (reason != null) #reason: reason,
    }),
  );
  @override
  BoardRejected $make(CopyWithData data) => BoardRejected(
    id: data.get(#id, or: $value.id),
    reason: data.get(#reason, or: $value.reason),
  );

  @override
  BoardRejectedCopyWith<$R2, BoardRejected, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoardRejectedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

