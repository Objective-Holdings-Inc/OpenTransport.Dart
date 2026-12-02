// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'deep.dart';

class DeepMapper extends ClassMapperBase<Deep> {
  DeepMapper._();

  static DeepMapper? _instance;
  static DeepMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DeepMapper._());
      PageMapper.ensureInitialized();
      InnerMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Deep';

  static Page<
    Page<
      Page<
        Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>>
      >
    >
  >
  _$chain(Deep v) => v.chain;
  static const Field<
    Deep,
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >
  >
  _f$chain = Field('chain', _$chain, hook: SerializationRefused());
  static List<
    Map<
      String,
      List<
        Map<
          String,
          List<
            Map<
              String,
              List<Map<String, List<Map<String, List<Map<String, int>>>>>>
            >
          >
        >
      >
    >
  >
  _$grid(Deep v) => v.grid;
  static const Field<
    Deep,
    List<
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >
  >
  _f$grid = Field('grid', _$grid, hook: SerializationRefused());
  static List<
    Map<
      String,
      List<
        Map<
          String,
          List<
            Map<
              String,
              List<Map<String, List<Map<String, List<Map<String, int>>>>>>
            >
          >
        >
      >
    >
  >?
  _$maybeGrid(Deep v) => v.maybeGrid;
  static const Field<
    Deep,
    List<
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >
  >
  _f$maybeGrid = Field('maybeGrid', _$maybeGrid, hook: SerializationRefused());

  @override
  final MappableFields<Deep> fields = const {
    #chain: _f$chain,
    #grid: _f$grid,
    #maybeGrid: _f$maybeGrid,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Deep _instantiate(DecodingData data) {
    return Deep(
      chain: data.dec(_f$chain),
      grid: data.dec(_f$grid),
      maybeGrid: data.dec(_f$maybeGrid),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin DeepMappable {
  DeepCopyWith<Deep, Deep, Deep> get copyWith =>
      _DeepCopyWithImpl<Deep, Deep>(this as Deep, $identity, $identity);
  @override
  String toString() {
    return DeepMapper.ensureInitialized().stringifyValue(this as Deep);
  }

  @override
  bool operator ==(Object other) {
    return DeepMapper.ensureInitialized().equalsValue(this as Deep, other);
  }

  @override
  int get hashCode {
    return DeepMapper.ensureInitialized().hashValue(this as Deep);
  }
}

extension DeepValueCopy<$R, $Out> on ObjectCopyWith<$R, Deep, $Out> {
  DeepCopyWith<$R, Deep, $Out> get $asDeep =>
      $base.as((v, t, t2) => _DeepCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class DeepCopyWith<$R, $In extends Deep, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  PageCopyWith<
    $R,
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >,
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >,
    Page<
      Page<
        Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>>
      >
    >
  >
  get chain;
  ListCopyWith<
    $R,
    Map<
      String,
      List<
        Map<
          String,
          List<
            Map<
              String,
              List<Map<String, List<Map<String, List<Map<String, int>>>>>>
            >
          >
        >
      >
    >,
    ObjectCopyWith<
      $R,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >
  >
  get grid;
  ListCopyWith<
    $R,
    Map<
      String,
      List<
        Map<
          String,
          List<
            Map<
              String,
              List<Map<String, List<Map<String, List<Map<String, int>>>>>>
            >
          >
        >
      >
    >,
    ObjectCopyWith<
      $R,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >
  >?
  get maybeGrid;
  $R call({
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >?
    chain,
    List<
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >?
    grid,
    List<
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >?
    maybeGrid,
  });
  DeepCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _DeepCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Deep, $Out>
    implements DeepCopyWith<$R, Deep, $Out> {
  _DeepCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Deep> $mapper = DeepMapper.ensureInitialized();
  @override
  PageCopyWith<
    $R,
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >,
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >,
    Page<
      Page<
        Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>>
      >
    >
  >
  get chain => $value.chain.copyWith.$chain((v) => call(chain: v));
  @override
  ListCopyWith<
    $R,
    Map<
      String,
      List<
        Map<
          String,
          List<
            Map<
              String,
              List<Map<String, List<Map<String, List<Map<String, int>>>>>>
            >
          >
        >
      >
    >,
    ObjectCopyWith<
      $R,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >
  >
  get grid => ListCopyWith(
    $value.grid,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(grid: v),
  );
  @override
  ListCopyWith<
    $R,
    Map<
      String,
      List<
        Map<
          String,
          List<
            Map<
              String,
              List<Map<String, List<Map<String, List<Map<String, int>>>>>>
            >
          >
        >
      >
    >,
    ObjectCopyWith<
      $R,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >,
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >
  >?
  get maybeGrid => $value.maybeGrid != null
      ? ListCopyWith(
          $value.maybeGrid!,
          (v, t) => ObjectCopyWith(v, $identity, t),
          (v) => call(maybeGrid: v),
        )
      : null;
  @override
  $R call({
    Page<
      Page<
        Page<
          Page<
            Page<Page<Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>>>
          >
        >
      >
    >?
    chain,
    List<
      Map<
        String,
        List<
          Map<
            String,
            List<
              Map<
                String,
                List<Map<String, List<Map<String, List<Map<String, int>>>>>>
              >
            >
          >
        >
      >
    >?
    grid,
    Object? maybeGrid = $none,
  }) => $apply(
    FieldCopyWithData({
      if (chain != null) #chain: chain,
      if (grid != null) #grid: grid,
      if (maybeGrid != $none) #maybeGrid: maybeGrid,
    }),
  );
  @override
  Deep $make(CopyWithData data) => Deep(
    chain: data.get(#chain, or: $value.chain),
    grid: data.get(#grid, or: $value.grid),
    maybeGrid: data.get(#maybeGrid, or: $value.maybeGrid),
  );

  @override
  DeepCopyWith<$R2, Deep, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _DeepCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

