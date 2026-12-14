// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generated code of `rich.catalog.json`: every kind, collection, closed generic, union, enum and flags type
// round-trips on both wires, the DTOs are immutable and compare by value, and a hand-built value cannot be changed
// through any route the language offers.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'fixtures/out/rich/rich.dart';

UuidValue uuid(int n) => UuidValue.fromString(
  '00000000-0000-0000-0000-${n.toRadixString(16).padLeft(12, '0')}',
);

/// Writes [value] on both wires with the given functions, reads each back, and checks the value and the bytes.
void roundTrip<T extends Object>(
  T value, {
  required WireReason Function(JsonWriter, T) writeJson,
  required T? Function(JsonReader) readJson,
  required WireReason Function(MessagePackWriter, T) writeMessagePack,
  required T? Function(MessagePackReader) readMessagePack,
}) {
  final json = JsonWriter();
  expect(writeJson(json, value), WireReason.none);
  final jsonReader = JsonReader(json.toBytes());
  final fromJson = readJson(jsonReader);
  expect(
    fromJson,
    isNotNull,
    reason: 'JSON read refused: ${jsonReader.reason.code}',
  );
  expect(jsonReader.finish(), WireReason.none);
  expect(fromJson, value, reason: 'the value read from JSON');
  final againJson = JsonWriter();
  expect(writeJson(againJson, fromJson!), WireReason.none);
  expect(againJson.toBytes(), json.toBytes());

  final pack = MessagePackWriter();
  expect(writeMessagePack(pack, value), WireReason.none);
  final packReader = MessagePackReader(pack.toBytes());
  final fromPack = readMessagePack(packReader);
  expect(
    fromPack,
    isNotNull,
    reason: 'MessagePack read refused: ${packReader.reason.code}',
  );
  expect(packReader.finish(), WireReason.none);
  expect(fromPack, value, reason: 'the value read from MessagePack');
  final againPack = MessagePackWriter();
  expect(writeMessagePack(againPack, fromPack!), WireReason.none);
  expect(againPack.toBytes(), pack.toBytes());
}

Everything everything() => Everything(
  binary128Value: Float128.fromDoubleExact(1.5),
  binary16Value: Float16.fromDoubleExact(0.5),
  binary32Value: Float32.fromDoubleExact(2.5),
  binary64Value: 3.25,
  booleanValue: true,
  bytesValue: Uint8List.fromList([1, 2, 3]),
  dateValue: LocalDate(2026, 11, 15),
  datetimeValue: OffsetDateTime.parse('2026-11-15T14:30:00.000000Z'),
  decimal128Value: Decimal128.parse('1.50'),
  decimal32Value: Decimal32.parse('7.25'),
  decimal64Value: Decimal64.parse('-0.001'),
  durationValue: const Duration(microseconds: 1500),
  int128Value: Int128.parse('-170141183460469231731687303715884105728'),
  int16Value: -300,
  int32Value: 2000000000,
  int64Value: 9007199254740993,
  int8Value: -128,
  jsonList: [JsonNull.instance, const JsonInteger(7), const JsonString('x')],
  jsonValue: JsonObject.fromMap({
    'a': JsonArray([const JsonBoolean(true), const JsonNumber(0.5)]),
  }),
  nullableDecimal: null,
  stringValue: 'héllo',
  timeValue: LocalTime(14, 30, 0, 250000),
  uint128Value: Uint128.parse('340282366920938463463374607431768211455'),
  uint16Value: 65535,
  uint32Value: 4294967295,
  uint64Value: Uint64.maxValue,
  uint8Value: 255,
  uriList: [
    UriValue.parse('https://example.com'),
    UriValue.parse('HTTP://EXAMPLE.com/a%7e'),
  ],
  uriValue: UriValue.parse('HTTP://EXAMPLE.com/a%7E'),
  uuidValue: uuid(1),
);

void main() {
  test('every kind of the slot table round-trips on both wires', () {
    roundTrip(
      everything(),
      writeJson: EverythingCodec.writeJson,
      readJson: EverythingCodec.readJson,
      writeMessagePack: EverythingCodec.writeMessagePack,
      readMessagePack: EverythingCodec.readMessagePack,
    );
    roundTrip(
      everything().copyWith(nullableDecimal: Decimal128.parse('9.9')),
      writeJson: EverythingCodec.writeJson,
      readJson: EverythingCodec.readJson,
      writeMessagePack: EverythingCodec.writeMessagePack,
      readMessagePack: EverythingCodec.readMessagePack,
    );
  });

  test(
    'collections, uuid keys, dates, decimals and nested containers round-trip',
    () {
      roundTrip(
        Containers(
          blobs: {
            'b': Uint8List.fromList([9]),
            'a': Uint8List(0),
          },
          grid: [
            [1, 2],
            [],
            [3],
          ],
          items: [1, null, 3],
          labels: {'z': 'last', 'a': 'first'},
          maybeLabels: null,
          maybeNames: ['x'],
          names: ['n'],
          nested: {
            'k': {'j': 5},
          },
          owners: {uuid(2): 'two', uuid(1): 'one'},
          payload: {'p': const JsonInteger(1)},
          tagsById: {
            uuid(1): [uuid(3), uuid(4)],
          },
        ),
        writeJson: ContainersCodec.writeJson,
        readJson: ContainersCodec.readJson,
        writeMessagePack: ContainersCodec.writeMessagePack,
        readMessagePack: ContainersCodec.readMessagePack,
      );
      roundTrip(
        Ids(
          byId: {uuid(5): everything()},
          many: [uuid(1), uuid(2)],
          manyMaybe: [uuid(1), null],
          maybe: null,
          pairs: {uuid(7): uuid(8)},
          rows: [
            {uuid(1): 'a'},
          ],
          single: uuid(9),
        ),
        writeJson: IdsCodec.writeJson,
        readJson: IdsCodec.readJson,
        writeMessagePack: IdsCodec.writeMessagePack,
        readMessagePack: IdsCodec.readMessagePack,
      );
      roundTrip(
        Moments(
          at: OffsetDateTime.parse('2026-11-15T14:30:00.000000+05:30'),
          clock: LocalTime(1, 2, 3),
          day: LocalDate(2000, 2, 29),
          days: {'d': LocalDate(2026, 1, 1)},
          maybeAt: null,
          span: const Duration(days: 2),
          spans: const [Duration(microseconds: 1), Duration(seconds: 5)],
        ),
        writeJson: MomentsCodec.writeJson,
        readJson: MomentsCodec.readJson,
        writeMessagePack: MomentsCodec.writeMessagePack,
        readMessagePack: MomentsCodec.readMessagePack,
      );
    },
  );

  test('a map with uuid keys is written in the order of the 16 bytes, not of the text', () {
    // `B0...` sorts before `a0...` as text and after it by its bytes (issue 3): the key is held upper case.
    const upper = UuidValue.raw('B0000000-0000-0000-0000-000000000000');
    final lower = UuidValue.fromString('a0000000-0000-0000-0000-000000000000');
    final value = Containers(
      blobs: {},
      grid: [],
      items: [],
      labels: {},
      maybeLabels: null,
      maybeNames: null,
      names: [],
      nested: {},
      owners: {upper: 'upper', lower: 'lower'},
      payload: {},
      tagsById: {},
    );
    final writer = JsonWriter();
    expect(ContainersCodec.writeJson(writer, value), WireReason.none);
    final text = writer.toText();
    expect(text.indexOf('a0000000'), lessThan(text.indexOf('b0000000')));
    // A read gives the canonical lower-case key, so the round trip is of the canonical value.
    roundTrip(
      value.copyWith(
        owners: {
          UuidValue.fromString('b0000000-0000-0000-0000-000000000000'): 'upper',
          lower: 'lower',
        },
      ),
      writeJson: ContainersCodec.writeJson,
      readJson: ContainersCodec.readJson,
      writeMessagePack: ContainersCodec.writeMessagePack,
      readMessagePack: ContainersCodec.readMessagePack,
    );
  });

  test('closed generics: Page<Sample>, Page<IdList>, Pair, a recursive Chain and Tree', () {
    final sample = Sample(
      id: uuid(1),
      kind: 'k',
      createdAt: OffsetDateTime.parse('2026-11-15T14:30:00.000000Z'),
      zoom: null,
      note: 'n',
      title: 't',
    );
    final box = Box(
      maybeValue: Page<Sample>(items: [sample], next: null, total: 1),
      nested: Page<IdList>(
        items: [
          IdList(ids: [uuid(1), uuid(2)]),
          IdList(ids: []),
        ],
        next: 'more',
        total: 2,
      ),
      numbers: Page<int>(items: [1, 2], next: null, total: 2),
      page: Page<Sample>(items: [sample, sample], next: 'x', total: 9),
      pairs: [
        const Pair<String, int?>(first: 'a', second: null),
        const Pair<String, int?>(first: 'b', second: 7),
      ],
    );
    roundTrip(
      box,
      writeJson: BoxCodec.writeJson,
      readJson: BoxCodec.readJson,
      writeMessagePack: BoxCodec.writeMessagePack,
      readMessagePack: BoxCodec.readMessagePack,
    );
    roundTrip(
      const Chain<int>(next: Chain<int>(next: null, value: 2), value: 1),
      writeJson: ChainOfInt32Codec.writeJson,
      readJson: ChainOfInt32Codec.readJson,
      writeMessagePack: ChainOfInt32Codec.writeMessagePack,
      readMessagePack: ChainOfInt32Codec.readMessagePack,
    );
    roundTrip(
      Tree(
        children: Page<Tree>(
          items: [
            Tree(
              children: Page<Tree>(items: [], next: null, total: 0),
              label: 'leaf',
            ),
          ],
          next: null,
          total: 1,
        ),
        label: 'root',
      ),
      writeJson: TreeCodec.writeJson,
      readJson: TreeCodec.readJson,
      writeMessagePack: TreeCodec.writeMessagePack,
      readMessagePack: TreeCodec.readMessagePack,
    );
  });

  test('unions, inheritance through an abstract generic, and flags with 64-bit masks', () {
    final started = Started(
      source: uuid(1),
      at: OffsetDateTime.parse('2026-11-15T14:30:00.000000Z'),
      plan: 'p',
    );
    final Event stopped = Stopped(
      source: uuid(2),
      at: OffsetDateTime.parse('2026-11-15T14:30:00.000000Z'),
      reason: null,
    );
    for (final event in <Event>[started, stopped]) {
      roundTrip(
        event,
        writeJson: EventCodec.writeJson,
        readJson: EventCodec.readJson,
        writeMessagePack: EventCodec.writeMessagePack,
        readMessagePack: EventCodec.readMessagePack,
      );
    }
    expect(switch (stopped) {
      Started() => 'started',
      Stopped() => 'stopped',
    }, 'stopped');
    final uses = Uses(
      amounts: {uuid(1): Decimal128.parse('1.5')},
      chain: const Chain<int>(next: null, value: 1),
      clocks: [LocalTime(1, 0, 0)],
      events: [started, stopped],
      letters: const [Letter(payload: 'body', subject: 'hello')],
      levels: const [Level.low, Level.high],
      mask: Mask64.high | Mask64.low,
      maybeClock: null,
      maybeDay: LocalDate(2026, 1, 2),
      maybeSpan: null,
      permissions: [Permission.read | Permission.write, Permission.none],
      prices: Page<Decimal128>(
        items: [Decimal128.parse('2.00')],
        next: null,
        total: 1,
      ),
      shapes: const {'c': Circle(label: null, radius: 2), 'a': Square(side: 3)},
      spans: {uuid(1): const Duration(hours: 1)},
      trees: const [],
    );
    roundTrip(
      uses,
      writeJson: UsesCodec.writeJson,
      readJson: UsesCodec.readJson,
      writeMessagePack: UsesCodec.writeMessagePack,
      readMessagePack: UsesCodec.readMessagePack,
    );
    // The whole 64-bit range of a flags type survives: 2^63 | 1 and 2^64 - 1, and two int64 values one double apart.
    final all = MessagePackWriter();
    expect(Mask64Codec.writeMessagePack(all, Mask64.all), WireReason.none);
    expect(
      Mask64Codec.readMessagePack(MessagePackReader(all.toBytes())),
      Mask64.all,
    );
    final json = JsonWriter();
    expect(Mask64Codec.writeJson(json, Mask64.all), WireReason.none);
    expect(json.toText(), '18446744073709551615');
    expect(
      EdgeCodec.readJson(
        JsonReader(Uint8List.fromList('9007199254740993'.codeUnits)),
      ),
      Edge.above,
    );
    expect(
      EdgeCodec.readJson(
        JsonReader(Uint8List.fromList('9007199254740992'.codeUnits)),
      ),
      Edge.below,
    );
  });

  test('a flags value with an undeclared bit is refused on read, and on write when it was cast', () {
    final reader = JsonReader(Uint8List.fromList('8'.codeUnits));
    expect(PermissionCodec.readJson(reader), isNull);
    expect(reader.reason, WireReason.flagsMask);
    final writer = JsonWriter();
    expect(
      PermissionCodec.writeJson(writer, 8 as Permission),
      WireReason.flagsMask,
    );
    final undeclared = JsonReader(Uint8List.fromList('7'.codeUnits));
    expect(LevelCodec.readJson(undeclared), isNull);
    expect(undeclared.reason, WireReason.undeclaredEnum);
  });

  group('a generated value is immutable', () {
    final containers = Containers(
      blobs: {
        'b': Uint8List.fromList([1]),
      },
      grid: [
        [1],
      ],
      items: [1],
      labels: {'a': 'b'},
      maybeLabels: {'c': 'd'},
      maybeNames: ['n'],
      names: ['m'],
      nested: {
        'k': {'j': 1},
      },
      owners: {uuid(1): 'x'},
      payload: {},
      tagsById: {
        uuid(1): [uuid(2)],
      },
    );

    test('through add, remove, clear and index assignment', () {
      expect(() => containers.names.add('x'), throwsUnsupportedError);
      expect(containers.names.clear, throwsUnsupportedError);
      expect(() => containers.names.remove('m'), throwsUnsupportedError);
      expect(() => containers.items[0] = 2, throwsUnsupportedError);
      expect(() => containers.labels['z'] = 'y', throwsUnsupportedError);
      expect(() => containers.labels.remove('a'), throwsUnsupportedError);
      expect(containers.labels.clear, throwsUnsupportedError);
      expect(() => containers.owners[uuid(9)] = 'y', throwsUnsupportedError);
      expect(() => containers.maybeLabels!['z'] = 'y', throwsUnsupportedError);
      expect(() => containers.maybeNames!.add('z'), throwsUnsupportedError);
    });

    test('nested collections are frozen all the way down', () {
      expect(() => containers.grid.first.add(2), throwsUnsupportedError);
      expect(() => containers.grid.add([]), throwsUnsupportedError);
      expect(() => containers.nested['k']!['j'] = 2, throwsUnsupportedError);
      expect(
        () => containers.tagsById[uuid(1)]!.add(uuid(3)),
        throwsUnsupportedError,
      );
    });

    test('through a cast to the mutable interface', () {
      final list = containers.names as List<Object?>;
      expect(() => list.add('x'), throwsUnsupportedError);
      final map = containers.labels as Map<Object?, Object?>;
      expect(() => map['q'] = 'v', throwsUnsupportedError);
    });

    test('bytes and the collections of a value that was read', () {
      expect(() => containers.blobs['b']![0] = 5, throwsUnsupportedError);
      final writer = JsonWriter();
      expect(ContainersCodec.writeJson(writer, containers), WireReason.none);
      final read = ContainersCodec.readJson(JsonReader(writer.toBytes()))!;
      expect(() => read.names.add('x'), throwsUnsupportedError);
      expect(() => read.grid.first.add(1), throwsUnsupportedError);
      expect(() => read.blobs['b']![0] = 5, throwsUnsupportedError);
      expect(() => read.tagsById[uuid(1)]!.clear(), throwsUnsupportedError);
    });

    test(
      'the source list is copied: changing it afterwards changes nothing',
      () {
        final source = ['a'];
        final value = Containers(
          blobs: {},
          grid: [],
          items: [],
          labels: {},
          maybeLabels: null,
          maybeNames: null,
          names: source,
          nested: {},
          owners: {},
          payload: {},
          tagsById: {},
        );
        source.add('b');
        expect(value.names, ['a']);
      },
    );

    test('a copy that changes one member leaves the original unchanged', () {
      final copy = containers.copyWith(names: ['other']);
      expect(copy.names, ['other']);
      expect(containers.names, ['m']);
      expect(copy.labels, containers.labels);
      expect(() => copy.names.add('x'), throwsUnsupportedError);
    });
  });

  test('a decimal128 member, a nullable one and a list keep the cohort on both wires: 1.50 is not 1.5', () {
    final wide = Decimal128.parse('1.50');
    final narrow = Decimal128.parse('1.5');
    final value = Money(
      amount: wide,
      amounts: [narrow, wide, Decimal128.parse('1E+3')],
      fee: Decimal32.parse('0.10'),
      maybeAmount: wide,
      rate: Decimal64.parse('2.500'),
      ratio: 0.5,
    );
    final json = JsonWriter();
    expect(MoneyCodec.writeJson(json, value), WireReason.none);
    expect(json.toText(), contains('1.50'));
    final fromJson = MoneyCodec.readJson(JsonReader(json.toBytes()))!;
    final msgPack = MessagePackWriter();
    expect(MoneyCodec.writeMessagePack(msgPack, value), WireReason.none);
    final fromMsgPack = MoneyCodec.readMessagePack(
      MessagePackReader(msgPack.toBytes()),
    )!;
    for (final read in [fromJson, fromMsgPack]) {
      expect(read.amount.sameDatum(wide), isTrue);
      expect(read.maybeAmount!.sameDatum(wide), isTrue);
      expect(read.amounts[0].sameDatum(narrow), isTrue);
      expect(read.amounts[1].sameDatum(wide), isTrue);
      expect(read.amounts[2].toString(), '1E+3');
    }
    final absent = value.copyWith(maybeAmount: null);
    final nullJson = JsonWriter();
    expect(MoneyCodec.writeJson(nullJson, absent), WireReason.none);
    expect(
      MoneyCodec.readJson(JsonReader(nullJson.toBytes()))!.maybeAmount,
      isNull,
    );
  });

  test('equality compares members, collections by their items, and hashCode follows', () {
    final a = Money(
      amount: Decimal128.parse('1.5'),
      amounts: [Decimal128.parse('1'), Decimal128.parse('2')],
      fee: Decimal32.parse('0.1'),
      maybeAmount: null,
      rate: Decimal64.parse('3'),
      ratio: 0.5,
    );
    final b = Money(
      amount: Decimal128.parse('1.5'),
      amounts: [Decimal128.parse('1'), Decimal128.parse('2')],
      fee: Decimal32.parse('0.1'),
      maybeAmount: null,
      rate: Decimal64.parse('3'),
      ratio: 0.5,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(a.copyWith(ratio: 0.25)));
    expect(a, isNot(a.copyWith(amounts: [Decimal128.parse('1')])));
    final bytesA = everything();
    final bytesB = everything();
    expect(bytesA, bytesB, reason: 'bytes and json members compare by items');
    expect(
      bytesA,
      isNot(bytesB.copyWith(bytesValue: Uint8List.fromList([1, 2, 4]))),
    );
    expect(a.toString(), contains('Money('));
  });

  test('a null in a non-nullable slot, an uppercase uuid and a wrong member order are refused', () {
    final noNull = JsonReader(
      Uint8List.fromList('{"author":null,"level":0,"text":"t"}'.codeUnits),
    );
    expect(NoteCodec.readJson(noNull), isNull);
    expect(noNull.reason, WireReason.nullNotAllowed);
    final upper = JsonReader(
      Uint8List.fromList(
        '{"author":"00000000-0000-0000-0000-00000000000A","level":0,"text":"t"}'
            .codeUnits,
      ),
    );
    expect(NoteCodec.readJson(upper), isNull);
    expect(upper.reason, WireReason.nonCanonicalText);
    final order = JsonReader(
      Uint8List.fromList(
        '{"level":0,"author":"00000000-0000-0000-0000-000000000001","text":"t"}'
            .codeUnits,
      ),
    );
    expect(NoteCodec.readJson(order), isNull);
    expect(order.reason, WireReason.memberOrder);
    final short = MessagePackReader(Uint8List.fromList([0x92, 0x00, 0x00]));
    expect(NoteCodec.readMessagePack(short), isNull);
    expect(short.reason, WireReason.missingMember);
  });

  test('a union refuses an undeclared case id and an undeclared tag', () {
    final json = JsonReader(
      Uint8List.fromList(
        '{"\$type":"circle2","label":null,"radius":1}'.codeUnits,
      ),
    );
    expect(ShapeCodec.readJson(json), isNull);
    expect(json.reason, WireReason.unionTag);
    final pack = MessagePackReader(
      Uint8List.fromList([0x93, 0x05, 0xc0, 0x01]),
    );
    expect(ShapeCodec.readMessagePack(pack), isNull);
    expect(pack.reason, WireReason.unionTag);
  });

  group('the depth limit holds through generated recursion (OT-WIRE-600)', () {
    Chain<int> chain(int levels) {
      Chain<int>? next;
      for (var i = 0; i < levels; i++) {
        next = Chain<int>(next: next, value: i);
      }
      return next!;
    }

    Uint8List jsonChain(int levels) => Uint8List.fromList(
      '${'{"next":' * levels}null${',"value":1}' * levels}'.codeUnits,
    );

    Uint8List packChain(int levels) => Uint8List.fromList([
      ...List.filled(levels, 0x92),
      0xc0,
      ...List.filled(levels, 0x01),
    ]);

    test('64 levels of a recursive type are written and read, the 65th is refused, on both wires', () {
      roundTrip(
        chain(64),
        writeJson: ChainOfInt32Codec.writeJson,
        readJson: ChainOfInt32Codec.readJson,
        writeMessagePack: ChainOfInt32Codec.writeMessagePack,
        readMessagePack: ChainOfInt32Codec.readMessagePack,
      );
      expect(
        ChainOfInt32Codec.writeJson(JsonWriter(), chain(65)),
        WireReason.depth,
      );
      expect(
        ChainOfInt32Codec.writeMessagePack(MessagePackWriter(), chain(65)),
        WireReason.depth,
      );
      final json = JsonReader(jsonChain(65));
      expect(ChainOfInt32Codec.readJson(json), isNull);
      expect(json.reason, WireReason.depth);
      final pack = MessagePackReader(packChain(65));
      expect(ChainOfInt32Codec.readMessagePack(pack), isNull);
      expect(pack.reason, WireReason.depth);
      expect(ChainOfInt32Codec.readJson(JsonReader(jsonChain(64))), isNotNull);
      expect(
        ChainOfInt32Codec.readMessagePack(MessagePackReader(packChain(64))),
        isNotNull,
      );
    });

    test('a hostile input nested 100,000 levels is refused depth on both wires, with no stack overflow', () {
      final json = JsonReader(jsonChain(100000));
      expect(ChainOfInt32Codec.readJson(json), isNull);
      expect(json.reason, WireReason.depth);
      final pack = MessagePackReader(packChain(100000));
      expect(ChainOfInt32Codec.readMessagePack(pack), isNull);
      expect(pack.reason, WireReason.depth);
    });

    test(
      'the same through a Tree, whose recursion goes through a generic Page',
      () {
        // Tree is an array of [Page<Tree>, label]; Page<Tree> is [items, next, total]; so a level is two arrays.
        final json = JsonReader(
          Uint8List.fromList(('{"children":{"items":[' * 50000).codeUnits),
        );
        expect(TreeCodec.readJson(json), isNull);
        expect(json.reason, WireReason.depth);
        final pack = MessagePackReader(
          Uint8List.fromList([
            for (var i = 0; i < 40000; i++) ...[0x92, 0x93, 0x91],
          ]),
        );
        expect(TreeCodec.readMessagePack(pack), isNull);
        expect(pack.reason, WireReason.depth);
      },
    );
  });
}
