// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'animal.dart';

class AnimalMapper extends ClassMapperBase<Animal> {
  AnimalMapper._();

  static AnimalMapper? _instance;
  static AnimalMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AnimalMapper._());
      PetMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Animal';

  static String _$name(Animal v) => v.name;
  static const Field<Animal, String> _f$name = Field(
    'name',
    _$name,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Animal> fields = const {#name: _f$name};

  @override
  final MappingHook hook = const SerializationRefused();
  static Animal _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Animal');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AnimalMappable {
  AnimalCopyWith<Animal, Animal, Animal> get copyWith;
}

abstract class AnimalCopyWith<$R, $In extends Animal, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? name});
  AnimalCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class CatMapper extends ClassMapperBase<Cat> {
  CatMapper._();

  static CatMapper? _instance;
  static CatMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = CatMapper._());
      PetMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Cat';

  static String _$name(Cat v) => v.name;
  static const Field<Cat, String> _f$name = Field(
    'name',
    _$name,
    hook: SerializationRefused(),
  );
  static String? _$owner(Cat v) => v.owner;
  static const Field<Cat, String> _f$owner = Field(
    'owner',
    _$owner,
    hook: SerializationRefused(),
  );
  static Map<String, String?> _$tags(Cat v) => v.tags;
  static const Field<Cat, Map<String, String?>> _f$tags = Field(
    'tags',
    _$tags,
    hook: SerializationRefused(),
  );
  static int _$lives(Cat v) => v.lives;
  static const Field<Cat, int> _f$lives = Field(
    'lives',
    _$lives,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Cat> fields = const {
    #name: _f$name,
    #owner: _f$owner,
    #tags: _f$tags,
    #lives: _f$lives,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = ChainedHook([
    SerializationRefused(),
    SerializationRefused(),
  ]);

  static Cat _instantiate(DecodingData data) {
    return Cat(
      name: data.dec(_f$name),
      owner: data.dec(_f$owner),
      tags: data.dec(_f$tags),
      lives: data.dec(_f$lives),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin CatMappable {
  CatCopyWith<Cat, Cat, Cat> get copyWith =>
      _CatCopyWithImpl<Cat, Cat>(this as Cat, $identity, $identity);
  @override
  String toString() {
    return CatMapper.ensureInitialized().stringifyValue(this as Cat);
  }

  @override
  bool operator ==(Object other) {
    return CatMapper.ensureInitialized().equalsValue(this as Cat, other);
  }

  @override
  int get hashCode {
    return CatMapper.ensureInitialized().hashValue(this as Cat);
  }
}

extension CatValueCopy<$R, $Out> on ObjectCopyWith<$R, Cat, $Out> {
  CatCopyWith<$R, Cat, $Out> get $asCat =>
      $base.as((v, t, t2) => _CatCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class CatCopyWith<$R, $In extends Cat, $Out>
    implements PetCopyWith<$R, $In, $Out> {
  @override
  MapCopyWith<$R, String, String?, ObjectCopyWith<$R, String?, String?>?>
  get tags;
  @override
  $R call({
    String? name,
    String? owner,
    Map<String, String?>? tags,
    int? lives,
  });
  CatCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _CatCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Cat, $Out>
    implements CatCopyWith<$R, Cat, $Out> {
  _CatCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Cat> $mapper = CatMapper.ensureInitialized();
  @override
  MapCopyWith<$R, String, String?, ObjectCopyWith<$R, String?, String?>?>
  get tags => MapCopyWith(
    $value.tags,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(tags: v),
  );
  @override
  $R call({
    String? name,
    Object? owner = $none,
    Map<String, String?>? tags,
    int? lives,
  }) => $apply(
    FieldCopyWithData({
      if (name != null) #name: name,
      if (owner != $none) #owner: owner,
      if (tags != null) #tags: tags,
      if (lives != null) #lives: lives,
    }),
  );
  @override
  Cat $make(CopyWithData data) => Cat(
    name: data.get(#name, or: $value.name),
    owner: data.get(#owner, or: $value.owner),
    tags: data.get(#tags, or: $value.tags),
    lives: data.get(#lives, or: $value.lives),
  );

  @override
  CatCopyWith<$R2, Cat, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _CatCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class PetMapper extends ClassMapperBase<Pet> {
  PetMapper._();

  static PetMapper? _instance;
  static PetMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PetMapper._());
      AnimalMapper.ensureInitialized();
      CatMapper.ensureInitialized();
      DogMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Pet';

  static String _$name(Pet v) => v.name;
  static const Field<Pet, String> _f$name = Field(
    'name',
    _$name,
    hook: SerializationRefused(),
  );
  static String? _$owner(Pet v) => v.owner;
  static const Field<Pet, String> _f$owner = Field(
    'owner',
    _$owner,
    hook: SerializationRefused(),
  );
  static Map<String, String?> _$tags(Pet v) => v.tags;
  static const Field<Pet, Map<String, String?>> _f$tags = Field(
    'tags',
    _$tags,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Pet> fields = const {
    #name: _f$name,
    #owner: _f$owner,
    #tags: _f$tags,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static Pet _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('Pet');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin PetMappable {
  PetCopyWith<Pet, Pet, Pet> get copyWith;
}

abstract class PetCopyWith<$R, $In extends Pet, $Out>
    implements AnimalCopyWith<$R, $In, $Out> {
  MapCopyWith<$R, String, String?, ObjectCopyWith<$R, String?, String?>?>
  get tags;
  @override
  $R call({String? name, String? owner, Map<String, String?>? tags});
  PetCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class DogMapper extends ClassMapperBase<Dog> {
  DogMapper._();

  static DogMapper? _instance;
  static DogMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DogMapper._());
      PetMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'Dog';

  static String _$name(Dog v) => v.name;
  static const Field<Dog, String> _f$name = Field(
    'name',
    _$name,
    hook: SerializationRefused(),
  );
  static String? _$owner(Dog v) => v.owner;
  static const Field<Dog, String> _f$owner = Field(
    'owner',
    _$owner,
    hook: SerializationRefused(),
  );
  static Map<String, String?> _$tags(Dog v) => v.tags;
  static const Field<Dog, Map<String, String?>> _f$tags = Field(
    'tags',
    _$tags,
    hook: SerializationRefused(),
  );
  static List<int> _$barks(Dog v) => v.barks;
  static const Field<Dog, List<int>> _f$barks = Field(
    'barks',
    _$barks,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Dog> fields = const {
    #name: _f$name,
    #owner: _f$owner,
    #tags: _f$tags,
    #barks: _f$barks,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = ChainedHook([
    SerializationRefused(),
    SerializationRefused(),
  ]);

  static Dog _instantiate(DecodingData data) {
    return Dog(
      name: data.dec(_f$name),
      owner: data.dec(_f$owner),
      tags: data.dec(_f$tags),
      barks: data.dec(_f$barks),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin DogMappable {
  DogCopyWith<Dog, Dog, Dog> get copyWith =>
      _DogCopyWithImpl<Dog, Dog>(this as Dog, $identity, $identity);
  @override
  String toString() {
    return DogMapper.ensureInitialized().stringifyValue(this as Dog);
  }

  @override
  bool operator ==(Object other) {
    return DogMapper.ensureInitialized().equalsValue(this as Dog, other);
  }

  @override
  int get hashCode {
    return DogMapper.ensureInitialized().hashValue(this as Dog);
  }
}

extension DogValueCopy<$R, $Out> on ObjectCopyWith<$R, Dog, $Out> {
  DogCopyWith<$R, Dog, $Out> get $asDog =>
      $base.as((v, t, t2) => _DogCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class DogCopyWith<$R, $In extends Dog, $Out>
    implements PetCopyWith<$R, $In, $Out> {
  @override
  MapCopyWith<$R, String, String?, ObjectCopyWith<$R, String?, String?>?>
  get tags;
  ListCopyWith<$R, int, ObjectCopyWith<$R, int, int>> get barks;
  @override
  $R call({
    String? name,
    String? owner,
    Map<String, String?>? tags,
    List<int>? barks,
  });
  DogCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _DogCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Dog, $Out>
    implements DogCopyWith<$R, Dog, $Out> {
  _DogCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Dog> $mapper = DogMapper.ensureInitialized();
  @override
  MapCopyWith<$R, String, String?, ObjectCopyWith<$R, String?, String?>?>
  get tags => MapCopyWith(
    $value.tags,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(tags: v),
  );
  @override
  ListCopyWith<$R, int, ObjectCopyWith<$R, int, int>> get barks => ListCopyWith(
    $value.barks,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(barks: v),
  );
  @override
  $R call({
    String? name,
    Object? owner = $none,
    Map<String, String?>? tags,
    List<int>? barks,
  }) => $apply(
    FieldCopyWithData({
      if (name != null) #name: name,
      if (owner != $none) #owner: owner,
      if (tags != null) #tags: tags,
      if (barks != null) #barks: barks,
    }),
  );
  @override
  Dog $make(CopyWithData data) => Dog(
    name: data.get(#name, or: $value.name),
    owner: data.get(#owner, or: $value.owner),
    tags: data.get(#tags, or: $value.tags),
    barks: data.get(#barks, or: $value.barks),
  );

  @override
  DogCopyWith<$R2, Dog, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _DogCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

