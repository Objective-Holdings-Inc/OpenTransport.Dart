// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

/// Every MessagePack token that carries the integer [value] as the int family: its format byte and
/// its big-endian payload, from the widest to the narrowest format that can hold it.
List<Uint8List> _allEncodings(BigInt value) {
  final out = <Uint8List>[];
  Uint8List be(int marker, BigInt v, int bytes) {
    final data = Uint8List(1 + bytes)..[0] = marker;
    var rest = v;
    for (var i = bytes; i >= 1; i--) {
      data[i] = (rest & BigInt.from(0xff)).toInt();
      rest >>= 8;
    }
    return data;
  }

  bool fits(BigInt min, BigInt max) => value >= min && value <= max;
  final bits = {1: 8, 2: 16, 4: 32, 8: 64};
  for (final entry in bits.entries) {
    final width = entry.value;
    final unsignedMax = (BigInt.one << width) - BigInt.one;
    final signedMin = -(BigInt.one << (width - 1));
    final signedMax = (BigInt.one << (width - 1)) - BigInt.one;
    final unsignedMarker = {8: 0xcc, 16: 0xcd, 32: 0xce, 64: 0xcf}[width]!;
    final signedMarker = {8: 0xd0, 16: 0xd1, 32: 0xd2, 64: 0xd3}[width]!;
    if (fits(BigInt.zero, unsignedMax)) {
      out.add(be(unsignedMarker, value, entry.key));
    }
    if (fits(signedMin, signedMax)) {
      out.add(be(signedMarker, value & unsignedMax, entry.key));
    }
  }
  if (fits(BigInt.zero, BigInt.from(127))) {
    out.add(Uint8List.fromList([value.toInt()]));
  }
  if (fits(BigInt.from(-32), -BigInt.one)) {
    out.add(Uint8List.fromList([value.toInt() & 0xff]));
  }
  return out;
}

/// The values at and around every boundary of every format.
List<BigInt> _boundaryValues() {
  final values = <BigInt>{};
  for (final width in [7, 8, 15, 16, 31, 32, 63, 64]) {
    for (final base in [BigInt.one << width, -(BigInt.one << width)]) {
      for (var delta = -2; delta <= 2; delta++) {
        values.add(base + BigInt.from(delta));
      }
    }
  }
  for (var v = -34; v <= 130; v++) {
    values.add(BigInt.from(v));
  }
  return values.toList();
}

void main() {
  final values = _boundaryValues();

  test('int64: the shortest format is accepted and every other format is non-shortest or range', () {
    var accepted = 0;
    for (final value in values) {
      final inRange =
          value >= -(BigInt.one << 63) &&
          value <= (BigInt.one << 63) - BigInt.one;
      final encodings = _allEncodings(value);
      final shortest = _shortest(encodings);
      for (final bytes in encodings) {
        final reader = MessagePackReader(bytes);
        final read = reader.readInt64();
        if (bytes == shortest && inRange) {
          expect(
            read,
            value.toInt(),
            reason: '$value as ${bytes.first.toRadixString(16)}',
          );
          expect(reader.finish(), WireReason.none);
          accepted++;
        } else if (inRange) {
          expect(
            read,
            isNull,
            reason: '$value as ${bytes.first.toRadixString(16)}',
          );
          expect(reader.reason, WireReason.nonShortest);
        }
      }
    }
    expect(accepted, greaterThan(100));
  });

  test('uint64: the shortest format is accepted, others are refused, negatives are range', () {
    for (final value in values) {
      final encodings = _allEncodings(value);
      final shortest = _shortest(encodings);
      for (final bytes in encodings) {
        final reader = MessagePackReader(bytes);
        final read = reader.readUint64();
        if (value.isNegative) {
          if (bytes == shortest) {
            expect(read, isNull);
            expect(reader.reason, WireReason.range, reason: '$value');
          }
        } else if (bytes == shortest) {
          expect(read?.toBigInt(), value, reason: '$value');
        } else {
          expect(read, isNull);
          expect(reader.reason, WireReason.nonShortest, reason: '$value');
        }
      }
    }
  });

  test('narrow kinds: range is judged on the shortest form', () {
    final kinds =
        <
          String,
          ({int bits, bool signed, int? Function(MessagePackReader) read})
        >{
          'int8': (bits: 8, signed: true, read: (r) => r.readInt8()),
          'int16': (bits: 16, signed: true, read: (r) => r.readInt16()),
          'int32': (bits: 32, signed: true, read: (r) => r.readInt32()),
          'uint8': (bits: 8, signed: false, read: (r) => r.readUint8()),
          'uint16': (bits: 16, signed: false, read: (r) => r.readUint16()),
          'uint32': (bits: 32, signed: false, read: (r) => r.readUint32()),
        };
    for (final entry in kinds.entries) {
      final kind = entry.value;
      final min = kind.signed ? -(BigInt.one << (kind.bits - 1)) : BigInt.zero;
      final max = kind.signed
          ? (BigInt.one << (kind.bits - 1)) - BigInt.one
          : (BigInt.one << kind.bits) - BigInt.one;
      for (final value in values) {
        final shortest = _shortest(_allEncodings(value));
        if (shortest == null) {
          continue;
        }
        final reader = MessagePackReader(shortest);
        final read = kind.read(reader);
        if (value >= min && value <= max) {
          expect(read, value.toInt(), reason: '${entry.key} $value');
        } else {
          expect(read, isNull, reason: '${entry.key} $value');
          expect(
            reader.reason,
            WireReason.range,
            reason: '${entry.key} $value',
          );
        }
      }
    }
  });

  test(
    'writers write the shortest format and refuse values outside the kind',
    () {
      for (final value in values) {
        final shortest = _shortest(_allEncodings(value));
        final inInt64 =
            value >= -(BigInt.one << 63) &&
            value <= (BigInt.one << 63) - BigInt.one;
        if (inInt64) {
          final writer = MessagePackWriter()..writeInt64(value.toInt());
          expect(writer.toBytes(), shortest, reason: '$value');
        }
        if (!value.isNegative && value < (BigInt.one << 64)) {
          final writer = MessagePackWriter()
            ..writeUint64(Uint64.fromBigInt(value));
          expect(writer.toBytes(), shortest, reason: '$value');
        }
      }
      final writer = MessagePackWriter();
      expect(writer.writeInt8(128), WireReason.range);
      expect(writer.writeInt8(-129), WireReason.range);
      expect(writer.writeUint8(-1), WireReason.range);
      expect(writer.writeUint32(0x100000000), WireReason.range);
      expect(writer.length, 0, reason: 'a refused value writes nothing');
    },
  );

  test('128-bit kinds are always fixext 16 and refuse the int family', () {
    final writer = MessagePackWriter()
      ..writeInt128(Int128.fromInt(5))
      ..writeUint128(Uint128.fromInt(5));
    expect(
      writer.toBytes(),
      Uint8List.fromList([
        0xd8,
        0x15,
        ...List.filled(15, 0),
        5,
        0xd8,
        0x16,
        ...List.filled(15, 0),
        5,
      ]),
    );
    final small = MessagePackReader(Uint8List.fromList([5]));
    expect(small.readInt128(), isNull);
    expect(small.reason, WireReason.wrongType);
    final reader = MessagePackReader(writer.toBytes());
    expect(reader.readInt128(), Int128.fromInt(5));
    expect(reader.readUint128(), Uint128.fromInt(5));
    expect(reader.finish(), WireReason.none);
  });

  test('a refused reader stays refused and keeps its first reason', () {
    final reader = MessagePackReader(Uint8List.fromList([0xd0, 0x05, 0x01]));
    expect(reader.readInt8(), isNull);
    expect(reader.reason, WireReason.nonShortest);
    expect(reader.readInt8(), isNull);
    expect(reader.finish(), WireReason.nonShortest);
  });
}

/// The shortest of the encodings: the one with the fewest bytes (every value has exactly one
/// shortest form in the int family, OT-WIRE-101).
Uint8List? _shortest(List<Uint8List> encodings) {
  Uint8List? best;
  for (final bytes in encodings) {
    if (best == null || bytes.length < best.length) {
      best = bytes;
    }
  }
  return best;
}
