// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// dart_mappable generates a mapper per DTO that could encode and decode it in its own form: a second wire form and a
// fail-open reader (review round 1, security B4, quality N1). Every generated class carries a hook that refuses
// every encode and decode, so none of the mapper entry points can write or build a DTO, while `copyWith`, `==`,
// `hashCode` and `toString` keep working.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';
import 'package:open_transport/open_transport.dart' show Float16;
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'fixtures/out/family/family.dart' as family;
import 'fixtures/out/frozen/frozen.dart' as frozen;
import 'fixtures/out/objects/objects.dart' as objects;
import 'fixtures/out/rich/rich.dart' as rich;

/// What one DTO must refuse: every public encode and decode entry point of its mapper and of the container.
void expectRefusesEveryRoute<T extends Object>(
  T value,
  ClassMapperBase<T> mapper,
) {
  final label = T.toString();
  void refused(String route, Object? Function() call) => expect(
    call,
    throwsA(_hookRefusal),
    reason: '$label: $route must throw the hook\'s refusal',
  );
  refused('encodeJson', () => mapper.encodeJson<T>(value));
  refused('encodeMap', () => mapper.encodeMap<T>(value));
  refused('encodeValue', () => mapper.encodeValue<T>(value));
  refused('decodeJson', () => mapper.decodeJson<T>('{}'));
  refused('decodeMap', () => mapper.decodeMap<T>({}));
  refused('decodeValue', () => mapper.decodeValue<T>({}));
  refused('globals.toJson', () => MapperContainer.globals.toJson(value));
  refused('globals.toMap', () => MapperContainer.globals.toMap(value));
  refused('globals.toValue', () => MapperContainer.globals.toValue(value));
  refused('globals.fromJson', () => MapperContainer.globals.fromJson<T>('{}'));
  refused('globals.fromMap', () => MapperContainer.globals.fromMap<T>({}));
  refused('globals.fromValue', () => MapperContainer.globals.fromValue<T>({}));
  refused('a list of it', () => MapperContainer.globals.toJson([value]));
  refused('a map of it', () => MapperContainer.globals.toJson({'a': value}));
  refused('encoder', () => mapper.encoder(value, EncodingContext()));
  refused(
    'decoder',
    () => mapper.decoder(<String, dynamic>{}, DecodingContext()),
  );
}

/// The refusal of the hook: its text is in the message of the (chained) exception, so a throw for another reason, such
/// as a missing parameter, does not pass.
final Matcher _hookRefusal = predicate(
  (Object? e) => '$e'.contains('never by dart_mappable'),
  'the refusal of SerializationRefused',
);

/// The routes that skip the class hook: building a value through `instantiate` from the fields, and encoding or decoding
/// one field at a time through `fields` (review round 2, NB1). [concrete] classes can be instantiated.
void expectRefusesFieldRoutes<T extends Object>(
  T value,
  ClassMapperBase<T> mapper, {
  required bool concrete,
  int fieldCount = 1,
  List<Type> typeArgs = const [],
}) {
  final label = T.toString();
  expect(mapper.fields.length, greaterThanOrEqualTo(fieldCount), reason: label);
  for (final f in mapper.fields.entries) {
    expect(
      () => f.value.encode(value, EncodingContext(args: () => typeArgs)),
      throwsA(_hookRefusal),
      reason: '$label.${f.key}: Field.encode must throw',
    );
    expect(
      () => f.value.decode<Object?>(
        <String, dynamic>{},
        DecodingContext(args: () => typeArgs),
      ),
      throwsA(_hookRefusal),
      reason: '$label.${f.key}: Field.decode must throw',
    );
  }
  if (concrete) {
    expect(
      () =>
          DecodingContext(args: () => typeArgs)
              .callWith<Object?, DecodingData<T>>(
                mapper.instantiate,
                DecodingData<T>(
                  <String, dynamic>{},
                  DecodingContext(args: () => typeArgs),
                ),
              ),
      throwsA(_hookRefusal),
      reason: '$label: instantiate must throw',
    );
  }
}

void main() {
  final id = UuidValue.fromString('00000000-0000-0000-0000-000000000001');

  test('a plain DTO, an inherited DTO, a union and its case', () {
    final flat = objects.Flat5(
      alpha: 1,
      beta: null,
      delta: Float16.fromBits(0x3c00),
      epsilon: null,
      gamma: 'g',
    );
    expectRefusesEveryRoute(flat, objects.Flat5Mapper.ensureInitialized());
    const tick = rich.Tick(count: 5);
    expectRefusesEveryRoute(tick, rich.TickMapper.ensureInitialized());
    const circle = objects.Circle(label: null, radius: 1);
    expectRefusesEveryRoute(circle, objects.CircleMapper.ensureInitialized());
    expect(
      () => objects.ShapeMapper.ensureInitialized().decodeMap<objects.Shape>({
        'label': null,
        'radius': 1,
      }),
      throwsA(anything),
    );
    expect(
      () => MapperContainer.globals.fromJson<objects.Shape>(
        '{"label":null,"radius":1}',
      ),
      throwsA(anything),
    );
  });

  test('a generic DTO, a DTO with a uuid map, and the abstract parents', () {
    final page = frozen.Page<int>(items: [1], total: 1);
    expectRefusesEveryRoute(page, frozen.PageMapper.ensureInitialized());
    final registry = objects.Registry(byId: {id: 'x'}, size: 1);
    expectRefusesEveryRoute(
      registry,
      objects.RegistryMapper.ensureInitialized(),
    );
    final inner = frozen.Inner(blob: Uint8List(0), ids: [id], labels: {});
    final holder = frozen.Holder(payload: inner, note: 'n');
    expectRefusesEveryRoute(holder, frozen.HolderMapper.ensureInitialized());
    expect(
      () => frozen.EnvelopeMapper.ensureInitialized()
          .decodeMap<frozen.Envelope<int>>({}),
      throwsA(anything),
    );
    final bytes = Uint8List(0);
    expect(bytes, isEmpty);
  });

  test(
    'copyWith, equality, hashCode and toString still work on every class',
    () {
      const tick = rich.Tick(count: 5);
      expect(tick.copyWith(count: 6).count, 6);
      expect(tick, const rich.Tick(count: 5));
      expect(tick.hashCode, const rich.Tick(count: 5).hashCode);
      expect(tick.toString(), contains('count: 5'));
      final page = frozen.Page<List<UuidValue>>(
        items: [
          [id],
        ],
        total: 1,
      );
      expect(page.copyWith(total: 2).total, 2);
      expect(
        page,
        frozen.Page<List<UuidValue>>(
          items: [
            [id],
          ],
          total: 1,
        ),
      );
      expect(
        page.hashCode,
        frozen.Page<List<UuidValue>>(
          items: [
            [id],
          ],
          total: 1,
        ).hashCode,
      );
      expect(page.toString(), contains('total: 1'));
      const objects.Shape circle = objects.Circle(label: 'c', radius: 1);
      expect(circle.copyWith(), circle);
      expect(circle.toString(), contains('radius: 1'));
      frozen.Inner inner() =>
          frozen.Inner(blob: Uint8List(0), ids: [id], labels: {});
      final holder = frozen.Holder(payload: inner(), note: 'n');
      expect(holder.copyWith(note: 'm').note, 'm');
      expect(holder, frozen.Holder(payload: inner(), note: 'n'));
    },
  );

  test('the field routes refuse too: instantiate with DecodingData and Field.encode and Field.decode, for every class kind', () {
    const tick = rich.Tick(count: 5);
    expectRefusesFieldRoutes(
      tick,
      rich.TickMapper.ensureInitialized(),
      concrete: true,
    );
    final page = frozen.Page<int>(items: [1], total: 1);
    expectRefusesFieldRoutes(
      page,
      frozen.PageMapper.ensureInitialized(),
      concrete: true,
      fieldCount: 2,
      typeArgs: [int],
    );
    // A case of a union: its mapper holds the fields of the sealed base too.
    final dog = family.Dog(name: 'Rex', owner: null, tags: {}, barks: [1]);
    expectRefusesFieldRoutes(
      dog,
      family.DogMapper.ensureInitialized(),
      concrete: true,
      fieldCount: 4,
    );
    // The sealed base and the abstract parent: no instance of their own, but the fields are still public.
    expectRefusesFieldRoutes(
      dog,
      family.AnimalMapper.ensureInitialized(),
      concrete: false,
    );
    expectRefusesFieldRoutes(
      dog,
      family.PetMapper.ensureInitialized(),
      concrete: false,
      fieldCount: 3,
    );
    // A class whose long member types are named by public aliases: its fields carry the hook as well.
    final deep = frozen.Deep(
      chain:
          frozen.Page<
            frozen.Page<
              frozen.Page<
                frozen.Page<
                  frozen.Page<
                    frozen.Page<
                      frozen.Page<
                        frozen.Page<
                          frozen.Page<
                            frozen.Page<
                              frozen.Page<
                                frozen.Page<
                                  frozen.Page<frozen.Page<frozen.Inner>>
                                >
                              >
                            >
                          >
                        >
                      >
                    >
                  >
                >
              >
            >
          >(
            items: [
              frozen.Page<
                frozen.Page<
                  frozen.Page<
                    frozen.Page<
                      frozen.Page<
                        frozen.Page<
                          frozen.Page<
                            frozen.Page<
                              frozen.Page<
                                frozen.Page<
                                  frozen.Page<
                                    frozen.Page<frozen.Page<frozen.Inner>>
                                  >
                                >
                              >
                            >
                          >
                        >
                      >
                    >
                  >
                >
              >(
                items: [
                  frozen.Page<
                    frozen.Page<
                      frozen.Page<
                        frozen.Page<
                          frozen.Page<
                            frozen.Page<
                              frozen.Page<
                                frozen.Page<
                                  frozen.Page<
                                    frozen.Page<
                                      frozen.Page<frozen.Page<frozen.Inner>>
                                    >
                                  >
                                >
                              >
                            >
                          >
                        >
                      >
                    >
                  >(
                    items: [
                      frozen.Page<
                        frozen.Page<
                          frozen.Page<
                            frozen.Page<
                              frozen.Page<
                                frozen.Page<
                                  frozen.Page<
                                    frozen.Page<
                                      frozen.Page<
                                        frozen.Page<frozen.Page<frozen.Inner>>
                                      >
                                    >
                                  >
                                >
                              >
                            >
                          >
                        >
                      >(
                        items: [
                          frozen.Page<
                            frozen.Page<
                              frozen.Page<
                                frozen.Page<
                                  frozen.Page<
                                    frozen.Page<
                                      frozen.Page<
                                        frozen.Page<
                                          frozen.Page<frozen.Page<frozen.Inner>>
                                        >
                                      >
                                    >
                                  >
                                >
                              >
                            >
                          >(
                            items: [
                              frozen.Page<
                                frozen.Page<
                                  frozen.Page<
                                    frozen.Page<
                                      frozen.Page<
                                        frozen.Page<
                                          frozen.Page<
                                            frozen.Page<
                                              frozen.Page<frozen.Inner>
                                            >
                                          >
                                        >
                                      >
                                    >
                                  >
                                >
                              >(
                                items: [
                                  frozen.Page<
                                    frozen.Page<
                                      frozen.Page<
                                        frozen.Page<
                                          frozen.Page<
                                            frozen.Page<
                                              frozen.Page<
                                                frozen.Page<frozen.Inner>
                                              >
                                            >
                                          >
                                        >
                                      >
                                    >
                                  >(
                                    items: [
                                      frozen.Page<
                                        frozen.Page<
                                          frozen.Page<
                                            frozen.Page<
                                              frozen.Page<
                                                frozen.Page<
                                                  frozen.Page<frozen.Inner>
                                                >
                                              >
                                            >
                                          >
                                        >
                                      >(
                                        items: [
                                          frozen.Page<
                                            frozen.Page<
                                              frozen.Page<
                                                frozen.Page<
                                                  frozen.Page<
                                                    frozen.Page<frozen.Inner>
                                                  >
                                                >
                                              >
                                            >
                                          >(
                                            items: [
                                              frozen.Page<
                                                frozen.Page<
                                                  frozen.Page<
                                                    frozen.Page<
                                                      frozen.Page<frozen.Inner>
                                                    >
                                                  >
                                                >
                                              >(
                                                items: [
                                                  frozen.Page<
                                                    frozen.Page<
                                                      frozen.Page<
                                                        frozen.Page<
                                                          frozen.Inner
                                                        >
                                                      >
                                                    >
                                                  >(
                                                    items: [
                                                      frozen.Page<
                                                        frozen.Page<
                                                          frozen.Page<
                                                            frozen.Inner
                                                          >
                                                        >
                                                      >(
                                                        items: [
                                                          frozen.Page<
                                                            frozen.Page<
                                                              frozen.Inner
                                                            >
                                                          >(
                                                            items: [
                                                              frozen.Page<
                                                                frozen.Inner
                                                              >(
                                                                items: const [],
                                                                total: 1,
                                                              ),
                                                            ],
                                                            total: 2,
                                                          ),
                                                        ],
                                                        total: 3,
                                                      ),
                                                    ],
                                                    total: 4,
                                                  ),
                                                ],
                                                total: 5,
                                              ),
                                            ],
                                            total: 6,
                                          ),
                                        ],
                                        total: 7,
                                      ),
                                    ],
                                    total: 8,
                                  ),
                                ],
                                total: 9,
                              ),
                            ],
                            total: 10,
                          ),
                        ],
                        total: 11,
                      ),
                    ],
                    total: 12,
                  ),
                ],
                total: 13,
              ),
            ],
            total: 14,
          ),
      grid: const [],
      maybeGrid: null,
    );
    expectRefusesFieldRoutes(
      deep,
      frozen.DeepMapper.ensureInitialized(),
      concrete: true,
      fieldCount: 3,
    );
    // A class that extends a closed generic: the inherited field `items` carries the hook as well.
    final names = frozen.Names(items: ['a'], tags: [id]);
    expectRefusesFieldRoutes(
      names,
      frozen.NamesMapper.ensureInitialized(),
      concrete: true,
      fieldCount: 2,
    );
    expectRefusesFieldRoutes(
      names,
      frozen.ListingMapper.ensureInitialized(),
      concrete: false,
      typeArgs: [String],
    );
    final holder = frozen.Holder(
      payload: frozen.Inner(blob: Uint8List(0), ids: [id], labels: {}),
      note: 'n',
    );
    expectRefusesFieldRoutes(
      holder,
      frozen.HolderMapper.ensureInitialized(),
      concrete: true,
      fieldCount: 2,
    );
    expectRefusesFieldRoutes(
      holder,
      frozen.EnvelopeMapper.ensureInitialized(),
      concrete: false,
      typeArgs: [frozen.Inner],
    );
    final inner = frozen.Inner(blob: Uint8List(0), ids: [id], labels: {});
    expectRefusesFieldRoutes(
      inner,
      frozen.InnerMapper.ensureInitialized(),
      concrete: true,
      fieldCount: 3,
    );
  });

  test(
    'copyWith, equality, hashCode and toString work for every class kind',
    () {
      final dog = family.Dog(
        name: 'Rex',
        owner: 'Ann',
        tags: {'a': 'b'},
        barks: [1],
      );
      final family.Animal animal = dog;
      expect(
        animal.copyWith(name: 'Max'),
        isA<family.Dog>().having((d) => d.barks, 'barks', [1]),
      );
      expect(
        dog,
        family.Dog(name: 'Rex', owner: 'Ann', tags: {'a': 'b'}, barks: [1]),
      );
      expect(
        dog.hashCode,
        family.Dog(
          name: 'Rex',
          owner: 'Ann',
          tags: {'a': 'b'},
          barks: [1],
        ).hashCode,
      );
      expect(dog.toString(), contains('Rex'));
      final names = frozen.Names(items: ['a'], tags: [id]);
      expect(names.copyWith(items: ['b']).items, ['b']);
      expect(names, frozen.Names(items: ['a'], tags: [id]));
      expect(names.hashCode, frozen.Names(items: ['a'], tags: [id]).hashCode);
      expect(names.toString(), contains('tags'));
      final page = frozen.Page<int>(items: [1], total: 1);
      expect(page.copyWith(total: 2).total, 2);
      expect(page, frozen.Page<int>(items: [1], total: 1));
      expect(page.hashCode, frozen.Page<int>(items: [1], total: 1).hashCode);
    },
  );
}
