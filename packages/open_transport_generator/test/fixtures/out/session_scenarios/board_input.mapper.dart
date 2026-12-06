// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'board_input.dart';

class BoardDeleteMapper extends ClassMapperBase<BoardDelete> {
  BoardDeleteMapper._();

  static BoardDeleteMapper? _instance;
  static BoardDeleteMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardDeleteMapper._());
      BoardInputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardDelete';

  @override
  final MappableFields<BoardDelete> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static BoardDelete _instantiate(DecodingData data) {
    return BoardDelete();
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardDeleteMappable {
  BoardDeleteCopyWith<BoardDelete, BoardDelete, BoardDelete> get copyWith =>
      _BoardDeleteCopyWithImpl<BoardDelete, BoardDelete>(
        this as BoardDelete,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoardDeleteMapper.ensureInitialized().stringifyValue(
      this as BoardDelete,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoardDeleteMapper.ensureInitialized().equalsValue(
      this as BoardDelete,
      other,
    );
  }

  @override
  int get hashCode {
    return BoardDeleteMapper.ensureInitialized().hashValue(this as BoardDelete);
  }
}

extension BoardDeleteValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoardDelete, $Out> {
  BoardDeleteCopyWith<$R, BoardDelete, $Out> get $asBoardDelete =>
      $base.as((v, t, t2) => _BoardDeleteCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoardDeleteCopyWith<$R, $In extends BoardDelete, $Out>
    implements BoardInputCopyWith<$R, $In, $Out> {
  @override
  $R call();
  BoardDeleteCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoardDeleteCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoardDelete, $Out>
    implements BoardDeleteCopyWith<$R, BoardDelete, $Out> {
  _BoardDeleteCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoardDelete> $mapper =
      BoardDeleteMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  BoardDelete $make(CopyWithData data) => BoardDelete();

  @override
  BoardDeleteCopyWith<$R2, BoardDelete, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoardDeleteCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class BoardInputMapper extends ClassMapperBase<BoardInput> {
  BoardInputMapper._();

  static BoardInputMapper? _instance;
  static BoardInputMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardInputMapper._());
      BoardDeleteMapper.ensureInitialized();
      BoardPatchMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardInput';

  @override
  final MappableFields<BoardInput> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  static BoardInput _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('BoardInput');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardInputMappable {
  BoardInputCopyWith<BoardInput, BoardInput, BoardInput> get copyWith;
}

abstract class BoardInputCopyWith<$R, $In extends BoardInput, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  BoardInputCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class BoardPatchMapper extends ClassMapperBase<BoardPatch> {
  BoardPatchMapper._();

  static BoardPatchMapper? _instance;
  static BoardPatchMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardPatchMapper._());
      BoardInputMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardPatch';

  static String? _$title(BoardPatch v) => v.title;
  static const Field<BoardPatch, String> _f$title = Field(
    'title',
    _$title,
    hook: SerializationRefused(),
  );
  static int? _$votes(BoardPatch v) => v.votes;
  static const Field<BoardPatch, int> _f$votes = Field(
    'votes',
    _$votes,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<BoardPatch> fields = const {
    #title: _f$title,
    #votes: _f$votes,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static BoardPatch _instantiate(DecodingData data) {
    return BoardPatch(title: data.dec(_f$title), votes: data.dec(_f$votes));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoardPatchMappable {
  BoardPatchCopyWith<BoardPatch, BoardPatch, BoardPatch> get copyWith =>
      _BoardPatchCopyWithImpl<BoardPatch, BoardPatch>(
        this as BoardPatch,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoardPatchMapper.ensureInitialized().stringifyValue(
      this as BoardPatch,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoardPatchMapper.ensureInitialized().equalsValue(
      this as BoardPatch,
      other,
    );
  }

  @override
  int get hashCode {
    return BoardPatchMapper.ensureInitialized().hashValue(this as BoardPatch);
  }
}

extension BoardPatchValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoardPatch, $Out> {
  BoardPatchCopyWith<$R, BoardPatch, $Out> get $asBoardPatch =>
      $base.as((v, t, t2) => _BoardPatchCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoardPatchCopyWith<$R, $In extends BoardPatch, $Out>
    implements BoardInputCopyWith<$R, $In, $Out> {
  @override
  $R call({String? title, int? votes});
  BoardPatchCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoardPatchCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoardPatch, $Out>
    implements BoardPatchCopyWith<$R, BoardPatch, $Out> {
  _BoardPatchCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoardPatch> $mapper =
      BoardPatchMapper.ensureInitialized();
  @override
  $R call({Object? title = $none, Object? votes = $none}) => $apply(
    FieldCopyWithData({
      if (title != $none) #title: title,
      if (votes != $none) #votes: votes,
    }),
  );
  @override
  BoardPatch $make(CopyWithData data) => BoardPatch(
    title: data.get(#title, or: $value.title),
    votes: data.get(#votes, or: $value.votes),
  );

  @override
  BoardPatchCopyWith<$R2, BoardPatch, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoardPatchCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

