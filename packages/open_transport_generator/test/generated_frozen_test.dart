// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Generic classes and the DTOs they hold: a closed generic use never takes a collection as a type argument (the catalog
// refuses it, `generic-argument-is-collection`), so a type argument is a scalar or a DTO, and a DTO freezes its own
// collections. Every collection member, own or inherited from a generic parent, is immutable on every route: built by
// hand, read by the generated reader, copied by `copyWith`; and the hash code of a value does not change after an
// attempt to change it (review round 1: quality B2a and B2b, security B5).
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'fixtures/out/frozen/frozen.dart';

UuidValue uuid(int n) => UuidValue.fromString(
  '00000000-0000-0000-0000-${n.toRadixString(16).padLeft(12, '0')}',
);

Inner inner([int n = 1]) => Inner(
  blob: Uint8List.fromList([n]),
  ids: [uuid(n)],
  labels: {
    'a': [n],
    'b': null,
  },
);

/// Writes [value] on both wires and reads it back with the generated reader.
List<T> readBack<T extends Object>(
  T value,
  WireReason Function(JsonWriter, T) writeJson,
  T? Function(JsonReader) readJson,
  WireReason Function(MessagePackWriter, T) writeMessagePack,
  T? Function(MessagePackReader) readMessagePack,
) {
  final json = JsonWriter();
  expect(writeJson(json, value), WireReason.none);
  final pack = MessagePackWriter();
  expect(writeMessagePack(pack, value), WireReason.none);
  return [
    readJson(JsonReader(json.toBytes()))!,
    readMessagePack(MessagePackReader(pack.toBytes()))!,
  ];
}

/// Tries every route the language offers to change [i], and checks it is unchanged and its hash code with it.
void expectInnerImmutable(Inner i) {
  final hash = i.hashCode;
  final before = [...i.ids];
  expect(() => i.blob[0] = 9, throwsUnsupportedError);
  expect(() => i.ids.add(uuid(5)), throwsUnsupportedError);
  expect(i.ids.clear, throwsUnsupportedError);
  expect(() => i.ids[0] = uuid(5), throwsUnsupportedError);
  expect(() => i.labels['z'] = [1], throwsUnsupportedError);
  expect(() => i.labels.remove('a'), throwsUnsupportedError);
  expect(() => i.labels['a']!.add(1), throwsUnsupportedError);
  expect(() => (i.ids as List<Object?>).add(uuid(6)), throwsUnsupportedError);
  expect(
    () => (i.labels as Map<Object?, Object?>)['q'] = null,
    throwsUnsupportedError,
  );
  expect(i.ids, before);
  expect(i.hashCode, hash);
}

void main() {
  group('a DTO that a closed generic holds', () {
    test('Page<Inner>, Pair<String, Inner> and Pair<Inner, Inner?>: the inner collections are frozen', () {
      final page = Page<Inner>(items: [inner(), inner(2)], total: 2);
      expectInnerImmutable(page.items[0]);
      expectInnerImmutable(page.items[1]);
      expect(() => page.items.add(inner()), throwsUnsupportedError);
      expectInnerImmutable(page.copyWith(total: 3).items[0]);
      final pair = Pair<String, Inner>(first: 'a', second: inner());
      expectInnerImmutable(pair.second);
      expectInnerImmutable(pair.copyWith(first: 'b').second);
      final both = Pair<Inner, Inner?>(first: inner(), second: null);
      expectInnerImmutable(both.first);
      expect(both.second, isNull);
    });

    test(
      'the list passed in is copied, and a changed source changes nothing',
      () {
        final source = [inner()];
        final page = Page<Inner>(items: source, total: 1);
        source.add(inner(2));
        expect(page.items, hasLength(1));
      },
    );

    test('a type argument without a collection is unchanged', () {
      final page = Page<int>(items: [1, 2], total: 2);
      expect(page.items, [1, 2]);
      expect(() => page.items.add(3), throwsUnsupportedError);
      expect(const Pair<String, int>(first: 'a', second: 1).second, 1);
    });
  });

  group('a non-generic class that extends a closed generic', () {
    test('Names extends Listing<String>: the inherited list and its own list are frozen, built and copied', () {
      final names = Names(items: ['a', 'b'], tags: [uuid(1)]);
      for (final n in [
        names,
        names.copyWith(tags: [uuid(2)]),
        names.copyWith(items: ['c']),
      ]) {
        final hash = n.hashCode;
        expect(() => n.items.add('x'), throwsUnsupportedError);
        expect(n.items.clear, throwsUnsupportedError);
        expect(() => n.tags.add(uuid(9)), throwsUnsupportedError);
        expect(
          () => (n.items as List<Object?>).add('y'),
          throwsUnsupportedError,
        );
        expect(n.hashCode, hash);
      }
    });

    test(
      'Names read by the generated reader: both lists are frozen (review B2a)',
      () {
        final names = Names(items: ['a'], tags: [uuid(1), uuid(2)]);
        for (final read in readBack(
          names,
          NamesCodec.writeJson,
          NamesCodec.readJson,
          NamesCodec.writeMessagePack,
          NamesCodec.readMessagePack,
        )) {
          expect(read, names);
          final hash = read.hashCode;
          expect(() => read.items.add('x'), throwsUnsupportedError);
          expect(read.tags.removeLast, throwsUnsupportedError);
          expect(
            () => read.copyWith(items: []).tags.add(uuid(3)),
            throwsUnsupportedError,
          );
          expect(read.hashCode, hash);
        }
      },
    );

    test('Holder extends Envelope<Inner>: the payload DTO is frozen, built, read and copied', () {
      final holder = Holder(payload: inner(), note: 'n');
      expectInnerImmutable(holder.payload);
      expectInnerImmutable(holder.copyWith(note: 'm').payload);
      for (final read in readBack(
        holder,
        HolderCodec.writeJson,
        HolderCodec.readJson,
        HolderCodec.writeMessagePack,
        HolderCodec.readMessagePack,
      )) {
        expect(read, holder);
        expectInnerImmutable(read.payload);
        expectInnerImmutable(read.copyWith(note: 'k').payload);
      }
    });
  });

  group('values a generated reader returns', () {
    test('Box: every Page, Pair and Inner it holds is frozen all the way down, on both wires', () {
      final box = Box(
        inners: Page<Inner>(items: [inner(), inner(2)], total: 2),
        maybe: Pair<Inner, Inner?>(first: inner(3), second: inner(4)),
        pair: Pair<String, Inner>(first: 'p', second: inner(5)),
        plain: Page<int>(items: [1], total: 1),
      );
      for (final read in readBack(
        box,
        BoxCodec.writeJson,
        BoxCodec.readJson,
        BoxCodec.writeMessagePack,
        BoxCodec.readMessagePack,
      )) {
        expect(read, box);
        final hash = read.hashCode;
        expectInnerImmutable(read.inners.items[1]);
        expectInnerImmutable(read.maybe!.first);
        expectInnerImmutable(read.maybe!.second!);
        expectInnerImmutable(read.pair.second);
        expect(() => read.plain.items.add(2), throwsUnsupportedError);
        expect(read.inners.items.removeLast, throwsUnsupportedError);
        expectInnerImmutable(
          read.copyWith(plain: Page<int>(items: [], total: 0)).inners.items[0],
        );
        expect(read.hashCode, hash);
      }
    });
  });
  group('long member types behind a public alias', () {
    test(
      'Deep is written and read on both wires; its collections stay frozen',
      () {
        // The generator names a type of more than 80 characters by a public alias; the alias is the type itself.
        final DeepChain chain =
            Page<
              Page<
                Page<
                  Page<
                    Page<
                      Page<
                        Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>
                      >
                    >
                  >
                >
              >
            >(
              items: [
                Page<
                  Page<
                    Page<
                      Page<
                        Page<
                          Page<Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>>
                        >
                      >
                    >
                  >
                >(
                  items: [
                    Page<
                      Page<
                        Page<
                          Page<
                            Page<
                              Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>
                            >
                          >
                        >
                      >
                    >(
                      items: [
                        Page<
                          Page<
                            Page<
                              Page<
                                Page<Page<Page<Page<Page<Page<Page<Inner>>>>>>>
                              >
                            >
                          >
                        >(
                          items: [
                            Page<
                              Page<
                                Page<
                                  Page<
                                    Page<Page<Page<Page<Page<Page<Inner>>>>>>
                                  >
                                >
                              >
                            >(
                              items: [
                                Page<
                                  Page<
                                    Page<
                                      Page<Page<Page<Page<Page<Page<Inner>>>>>>
                                    >
                                  >
                                >(
                                  items: [
                                    Page<
                                      Page<
                                        Page<
                                          Page<Page<Page<Page<Page<Inner>>>>>
                                        >
                                      >
                                    >(
                                      items: [
                                        Page<
                                          Page<
                                            Page<Page<Page<Page<Page<Inner>>>>>
                                          >
                                        >(
                                          items: [
                                            Page<
                                              Page<
                                                Page<Page<Page<Page<Inner>>>>
                                              >
                                            >(
                                              items: [
                                                Page<
                                                  Page<Page<Page<Page<Inner>>>>
                                                >(
                                                  items: [
                                                    Page<
                                                      Page<Page<Page<Inner>>>
                                                    >(
                                                      items: [
                                                        Page<Page<Page<Inner>>>(
                                                          items: [
                                                            Page<Page<Inner>>(
                                                              items: [
                                                                Page<Inner>(
                                                                  items: [
                                                                    inner(7),
                                                                  ],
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
            );
        final DeepGrid grid = [
          {
            'a': [
              {
                'b': [
                  {
                    'c': [
                      {
                        'd': [
                          {
                            'e': [
                              {'f': 1},
                            ],
                          },
                        ],
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ];
        final deep = Deep(chain: chain, grid: grid, maybeGrid: null);
        for (final read in readBack(
          deep,
          DeepCodec.writeJson,
          DeepCodec.readJson,
          DeepCodec.writeMessagePack,
          DeepCodec.readMessagePack,
        )) {
          expect(read, deep);
          expect(read.hashCode, deep.hashCode);
          expect(read.maybeGrid, isNull);
          expect(() => read.grid.add({}), throwsUnsupportedError);
          expect(() => read.grid[0]['x'] = [], throwsUnsupportedError);
          expect(read.copyWith(maybeGrid: grid).maybeGrid, grid);
          expect(
            () => read.copyWith(maybeGrid: grid).maybeGrid!.clear(),
            throwsUnsupportedError,
          );
        }
      },
    );
  });
}
