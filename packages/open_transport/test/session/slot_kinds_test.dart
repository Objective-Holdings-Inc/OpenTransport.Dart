// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OPEN carries a slot of every path-parameter kind of OT-CAT-062 (OT-SES-110): the value of the slot is the wire form of
// its kind and nothing else. The expected bytes are the goldens of vectors/wire.json (boolean, time, datetime) and the
// canonical forms of OT-WIRE-102 and OT-WIRE-103; the refusals are the refusal vectors of the same kinds, read through
// an OPEN parameter.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:test/test.dart';

const _key = 'v1/t/{p}';

OperationCatalog _catalogOf(SlotKind kind) => _SingleCatalog(kind);

Uint8List _hex(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

String _toHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The payload of an `Open` in MessagePack: the array of two, the key, the array of one and the slot bytes.
String _msgpackOpen(String slotHex) =>
    '92a8${_toHex(Uint8List.fromList(utf8.encode(_key)))}91$slotHex';

String _jsonOpen(String slotJson) =>
    '{"operation":"$_key","parameters":{"p":$slotJson}}';

typedef _Golden = ({
  String name,
  SlotKind kind,
  SlotValue value,
  String msgpack,
  String json,
});

final _goldens = <_Golden>[
  (
    name: 'boolean true',
    kind: SlotKind.boolean,
    value: const BooleanSlotValue(true),
    msgpack: 'c3',
    json: 'true',
  ),
  (
    name: 'boolean false',
    kind: SlotKind.boolean,
    value: const BooleanSlotValue(false),
    msgpack: 'c2',
    json: 'false',
  ),
  (
    name: 'int8 -1',
    kind: SlotKind.int8,
    value: const Int8SlotValue(-1),
    msgpack: 'ff',
    json: '-1',
  ),
  (
    name: 'int8 minimum',
    kind: SlotKind.int8,
    value: const Int8SlotValue(-128),
    msgpack: 'd080',
    json: '-128',
  ),
  (
    name: 'int16 -129',
    kind: SlotKind.int16,
    value: const Int16SlotValue(-129),
    msgpack: 'd1ff7f',
    json: '-129',
  ),
  (
    name: 'int64 minimum',
    kind: SlotKind.int64,
    value: const Int64SlotValue(-9223372036854775808),
    msgpack: 'd38000000000000000',
    json: '-9223372036854775808',
  ),
  (
    name: 'int128 -1',
    kind: SlotKind.int128,
    value: Int128SlotValue(Int128.fromInt(-1)),
    msgpack: 'd815ffffffffffffffffffffffffffffffff',
    json: '-1',
  ),
  (
    name: 'uint8 maximum',
    kind: SlotKind.uint8,
    value: const Uint8SlotValue(255),
    msgpack: 'ccff',
    json: '255',
  ),
  (
    name: 'uint16 maximum',
    kind: SlotKind.uint16,
    value: const Uint16SlotValue(65535),
    msgpack: 'cdffff',
    json: '65535',
  ),
  (
    name: 'uint32 maximum',
    kind: SlotKind.uint32,
    value: const Uint32SlotValue(4294967295),
    msgpack: 'ceffffffff',
    json: '4294967295',
  ),
  (
    name: 'uint64 maximum',
    kind: SlotKind.uint64,
    value: const Uint64SlotValue(Uint64.maxValue),
    msgpack: 'cfffffffffffffffff',
    json: '18446744073709551615',
  ),
  (
    name: 'uint128 one',
    kind: SlotKind.uint128,
    value: Uint128SlotValue(Uint128.fromBigInt(BigInt.one)),
    msgpack: 'd81600000000000000000000000000000001',
    json: '1',
  ),
  (
    name: 'int128 2^64, beyond the low 64 bits',
    kind: SlotKind.int128,
    value: Int128SlotValue(Int128.fromBigInt(BigInt.two.pow(64))),
    msgpack: 'd81500000000000000010000000000000000',
    json: '18446744073709551616',
  ),
  (
    name: 'int128 minimum',
    kind: SlotKind.int128,
    value: Int128SlotValue(Int128.fromBigInt(-BigInt.two.pow(127))),
    msgpack: 'd81580000000000000000000000000000000',
    json: '-170141183460469231731687303715884105728',
  ),
  (
    name: 'uint128 maximum',
    kind: SlotKind.uint128,
    value: Uint128SlotValue(
      Uint128.fromBigInt(BigInt.two.pow(128) - BigInt.one),
    ),
    msgpack: 'd816ffffffffffffffffffffffffffffffff',
    json: '340282366920938463463374607431768211455',
  ),
  (
    name: 'time midnight',
    kind: SlotKind.time,
    value: const TimeSlotValue(LocalTime.midnight),
    msgpack: 'af30303a30303a30302e303030303030',
    json: '"00:00:00.000000"',
  ),
  (
    name: 'datetime utc',
    kind: SlotKind.dateTime,
    value: DateTimeSlotValue(
      OffsetDateTime.parse('2026-11-15T14:30:00.000000Z'),
    ),
    msgpack: 'bb323032362d31312d31355431343a33303a30302e3030303030305a',
    json: '"2026-11-15T14:30:00.000000Z"',
  ),
  (
    name: 'datetime with a non-zero offset',
    kind: SlotKind.dateTime,
    value: DateTimeSlotValue(
      OffsetDateTime.parse('2026-11-15T14:30:00.000000+05:30'),
    ),
    msgpack:
        'd920323032362d31312d31355431343a33303a30302e3030303030302b30353a3330',
    json: '"2026-11-15T14:30:00.000000+05:30"',
  ),
];

void main() {
  for (final g in _goldens) {
    for (final codec in SessionCodecKind.values) {
      final isMsgpack = codec == SessionCodecKind.messagePack;
      test('${g.name} writes its wire form in ${codec.name}', () {
        Uint8List? bytes;
        final reason = ProtocolCodec.writeOpen(
          codec,
          Open(_key, [OpenParameter('p', g.value)]),
          (b) => bytes = b,
        );
        expect(reason, WireReason.none);
        expect(
          isMsgpack ? _toHex(bytes!) : utf8.decode(bytes!),
          isMsgpack ? _msgpackOpen(g.msgpack) : _jsonOpen(g.json),
        );
      });

      test('${g.name} reads back from ${codec.name}', () {
        final payload = isMsgpack
            ? _hex(_msgpackOpen(g.msgpack))
            : Uint8List.fromList(utf8.encode(_jsonOpen(g.json)));
        final read = ProtocolCodec.readOpen(codec, payload, _catalogOf(g.kind));
        expect(read.reason, WireReason.none);
        final value = read.value!.parameters.single.value;
        expect(value.runtimeType, g.value.runtimeType);
        expect(_describe(value), _describe(g.value));
      });
    }
  }

  group('refusals are the refusal vectors of the kind', () {
    final refusals =
        <
          ({
            String id,
            SlotKind kind,
            SessionCodecKind codec,
            String slot,
            WireReason reason,
          })
        >[
          (
            id: 'boolean.refuse.int-family',
            kind: SlotKind.boolean,
            codec: SessionCodecKind.messagePack,
            slot: '01',
            reason: WireReason.wrongType,
          ),
          (
            id: 'boolean.refuse.quoted',
            kind: SlotKind.boolean,
            codec: SessionCodecKind.json,
            slot: '"true"',
            reason: WireReason.wrongType,
          ),
          (
            id: 'int8.refuse.text.plus-sign',
            kind: SlotKind.int8,
            codec: SessionCodecKind.json,
            slot: '+1',
            reason: WireReason.syntax,
          ),
          (
            id: 'int8.refuse.text.above-max',
            kind: SlotKind.int8,
            codec: SessionCodecKind.json,
            slot: '128',
            reason: WireReason.range,
          ),
          (
            id: 'int8.refuse.text.quoted',
            kind: SlotKind.int8,
            codec: SessionCodecKind.json,
            slot: '"1"',
            reason: WireReason.wrongType,
          ),
          (
            id: 'uint8.refuse.text.leading-zero',
            kind: SlotKind.uint8,
            codec: SessionCodecKind.json,
            slot: '01',
            reason: WireReason.syntax,
          ),
          // MessagePack refusals of the integer kinds (ieee.json).
          (
            id: 'int16.refuse.wrong-type-str',
            kind: SlotKind.int16,
            codec: SessionCodecKind.messagePack,
            slot: 'a131',
            reason: WireReason.wrongType,
          ),
          (
            id: 'int16.refuse.range-above-max',
            kind: SlotKind.int16,
            codec: SessionCodecKind.messagePack,
            slot: 'cd8000',
            reason: WireReason.range,
          ),
          (
            id: 'int64.refuse.non-shortest-wider-format',
            kind: SlotKind.int64,
            codec: SessionCodecKind.messagePack,
            slot: 'cf0000000000000005',
            reason: WireReason.nonShortest,
          ),
          (
            id: 'uint16.refuse.range-negative',
            kind: SlotKind.uint16,
            codec: SessionCodecKind.messagePack,
            slot: 'ff',
            reason: WireReason.range,
          ),
          (
            id: 'uint32.refuse.int32-format',
            kind: SlotKind.uint32,
            codec: SessionCodecKind.messagePack,
            slot: 'd27fffffff',
            reason: WireReason.nonShortest,
          ),
          // MessagePack refusals of the 128-bit kinds and of time: an integer is no extension and no text (wire.json, ieee.json).
          (
            id: 'int128.refuse.int-family',
            kind: SlotKind.int128,
            codec: SessionCodecKind.messagePack,
            slot: '05',
            reason: WireReason.wrongType,
          ),
          (
            id: 'int128.refuse.int-family-positive-fixint-max',
            kind: SlotKind.int128,
            codec: SessionCodecKind.messagePack,
            slot: '7f',
            reason: WireReason.wrongType,
          ),
          (
            id: 'int128.refuse.int-family-uint64-format-max',
            kind: SlotKind.int128,
            codec: SessionCodecKind.messagePack,
            slot: 'cfffffffffffffffff',
            reason: WireReason.wrongType,
          ),
          (
            id: 'int128.refuse.int-family-negative-fixint-min',
            kind: SlotKind.int128,
            codec: SessionCodecKind.messagePack,
            slot: 'e0',
            reason: WireReason.wrongType,
          ),
          (
            id: 'int128.refuse.int-family-int64-format-min',
            kind: SlotKind.int128,
            codec: SessionCodecKind.messagePack,
            slot: 'd38000000000000000',
            reason: WireReason.wrongType,
          ),
          (
            id: 'uint128.refuse.int-family',
            kind: SlotKind.uint128,
            codec: SessionCodecKind.messagePack,
            slot: '05',
            reason: WireReason.wrongType,
          ),
          (
            id: 'uint128.refuse.int-family-positive-fixint-max',
            kind: SlotKind.uint128,
            codec: SessionCodecKind.messagePack,
            slot: '7f',
            reason: WireReason.wrongType,
          ),
          (
            id: 'uint128.refuse.int-family-uint64-format-max',
            kind: SlotKind.uint128,
            codec: SessionCodecKind.messagePack,
            slot: 'cfffffffffffffffff',
            reason: WireReason.wrongType,
          ),
          (
            id: 'time.refuse.tick-count-integer',
            kind: SlotKind.time,
            codec: SessionCodecKind.messagePack,
            slot: 'cf0000000000000000',
            reason: WireReason.wrongType,
          ),
          (
            id: 'uint8.refuse.text.above-max',
            kind: SlotKind.uint8,
            codec: SessionCodecKind.json,
            slot: '256',
            reason: WireReason.range,
          ),
        ];
    for (final r in refusals) {
      test(r.id, () {
        final isMsgpack = r.codec == SessionCodecKind.messagePack;
        final payload = isMsgpack
            ? _hex(_msgpackOpen(r.slot))
            : Uint8List.fromList(utf8.encode(_jsonOpen(r.slot)));
        final read = ProtocolCodec.readOpen(
          r.codec,
          payload,
          _catalogOf(r.kind),
        );
        expect(read.reason, r.reason);
        expect(read.value, isNull);
      });
    }
  });

  test('a writer refuses a value outside its kind and writes nothing', () {
    const outside = <SlotValue>[
      Int8SlotValue(128),
      Int16SlotValue(32768),
      Int16SlotValue(-32769),
      Uint8SlotValue(256),
      Uint8SlotValue(-1),
      Uint16SlotValue(65536),
      Uint32SlotValue(4294967296),
    ];
    for (final value in outside) {
      for (final codec in SessionCodecKind.values) {
        Uint8List? bytes;
        final reason = ProtocolCodec.writeOpen(
          codec,
          Open(_key, [OpenParameter('p', value)]),
          (b) => bytes = b,
        );
        expect(
          reason,
          WireReason.range,
          reason: '${_describe(value)} ${codec.name}',
        );
        expect(bytes, isNull, reason: codec.name);
      }
    }
  });
}

String _describe(SlotValue value) => switch (value) {
  BooleanSlotValue(:final value) => 'bool $value',
  Int8SlotValue(:final value) => 'int8 $value',
  Int16SlotValue(:final value) => 'int16 $value',
  Int64SlotValue(:final value) => 'int64 $value',
  Int128SlotValue(:final value) => 'int128 $value',
  Uint8SlotValue(:final value) => 'uint8 $value',
  Uint16SlotValue(:final value) => 'uint16 $value',
  Uint32SlotValue(:final value) => 'uint32 $value',
  Uint64SlotValue(:final value) => 'uint64 $value',
  Uint128SlotValue(:final value) => 'uint128 $value',
  TimeSlotValue(:final value) => 'time $value',
  DateTimeSlotValue(:final value) => 'datetime $value',
  _ => throw StateError('not a slot of a new kind: $value'),
};

final class _SingleCatalog implements OperationCatalog {
  _SingleCatalog(SlotKind kind)
    : _descriptor = OperationDescriptor(
        key: _key,
        shape: CallShape.unary,
        parameters: [ParameterSlot('p', kind)],
        roles: const [],
      );

  final OperationDescriptor _descriptor;

  @override
  String get version => '1.0';

  @override
  OperationDescriptor? tryGet(String key) => key == _key ? _descriptor : null;
}
