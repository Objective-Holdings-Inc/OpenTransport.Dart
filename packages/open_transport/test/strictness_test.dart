// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-001: every accepted input writes back to exactly the same bytes, so a reader accepts one
// form per value and nothing else. Random and mutated inputs go into every numeric reader; a read
// never throws, and whatever it accepts must round trip byte for byte.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'support/kind_codecs.dart';

const List<String> _kinds = [
  'int8', 'int16', 'int32', 'int64', 'uint8', 'uint16', 'uint32', 'uint64', //
  'int128',
  'uint128',
  'duration',
  'binary16',
  'binary32',
  'binary64',
  'binary128',
  'decimal32', 'decimal64', 'decimal128',
];

/// Seed inputs per kind: canonical MessagePack and JSON of a few values, written by the package.
List<Uint8List> _msgPackSeeds(Random random) {
  final seeds = <Uint8List>[];
  for (var i = 0; i < 40; i++) {
    final writer = MessagePackWriter()
      ..writeInt64(random.nextInt(1 << 30) - (1 << 29))
      ..writeUint64(
        Uint64.fromBits(
          (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32),
        ),
      )
      ..writeInt128(
        Int128.fromParts(random.nextInt(1 << 32), random.nextInt(1 << 32)),
      )
      ..writeUint128(
        Uint128.fromParts(random.nextInt(1 << 32), random.nextInt(1 << 32)),
      )
      ..writeBinary64(random.nextDouble())
      ..writeDecimal128(Decimal128.fromInt(random.nextInt(1 << 30)))
      ..writeDecimal64(
        Decimal64.fromDatum(
          negative: false,
          coefficient: BigInt.from(random.nextInt(1 << 30)),
          exponent: -2,
        ),
      )
      ..writeDecimal32(
        Decimal32.fromDatum(
          negative: true,
          coefficient: BigInt.from(random.nextInt(9999999) + 1),
          exponent: 3,
        ),
      );
    final all = writer.toBytes();
    // Cut the stream into its values: every value starts at a marker the writers produced.
    seeds.add(all);
  }
  return seeds;
}

void main() {
  test('MessagePack: random bytes are never accepted in a form the writer would not write', () {
    final random = Random(31);
    for (final kind in _kinds) {
      final codec = kindCodec(kind)!;
      var accepted = 0;
      for (var i = 0; i < 40000; i++) {
        final length = 1 + random.nextInt(19);
        final bytes = Uint8List(length);
        for (var j = 0; j < length; j++) {
          bytes[j] = random.nextInt(256);
        }
        // Bias a share of the inputs toward real headers so that the deeper checks are reached.
        if (i.isEven) {
          bytes[0] = const [
            0xd5,
            0xd6,
            0xd7,
            0xd8,
            0xca,
            0xcb,
            0xcc,
            0xcd,
            0xce,
            0xcf,
            0xd0,
            0xd1,
            0xd2,
            0xd3,
          ][random.nextInt(14)];
          if (length > 1 && bytes[0] >= 0xd5 && bytes[0] <= 0xd8) {
            bytes[1] = 0x12 + random.nextInt(7);
          }
        }
        final read = codec.fromMsgPack(bytes);
        if (read.value == null) {
          expect(
            read.reason,
            isNot(WireReason.none),
            reason: '$kind ${bytesToHex(bytes)}',
          );
          continue;
        }
        accepted++;
        final written = codec.toMsgPack(read.value!);
        expect(
          written.reason,
          WireReason.none,
          reason: '$kind ${bytesToHex(bytes)}',
        );
        expect(
          bytesToHex(written.bytes!),
          bytesToHex(bytes),
          reason: '$kind accepted a second form',
        );
      }
      expect(
        accepted,
        greaterThan(0),
        reason: '$kind: the fuzz reached no accepted value',
      );
    }
  });

  test('MessagePack: single-byte mutations of canonical encodings are refused or identical', () {
    final random = Random(32);
    for (final seed in _msgPackSeeds(random)) {
      // Each of the eight values in the seed stream is tried by its own reader in turn.
      for (var i = 0; i < seed.length; i++) {
        final mutated = Uint8List.fromList(seed)..[i] ^= 1 << random.nextInt(8);
        final reader = MessagePackReader(mutated);
        final values = <Object?>[
          reader.readInt64(),
          reader.readUint64(),
          reader.readInt128(),
          reader.readUint128(),
          reader.readBinary64(),
          reader.readDecimal128(),
          reader.readDecimal64(),
          reader.readDecimal32(),
        ];
        if (reader.reason != WireReason.none) {
          continue;
        }
        // Everything was accepted: the mutation was in a payload, and the stream must round trip.
        final writer = MessagePackWriter()
          ..writeInt64(values[0]! as int)
          ..writeUint64(values[1]! as Uint64)
          ..writeInt128(values[2]! as Int128)
          ..writeUint128(values[3]! as Uint128);
        expect(writer.writeBinary64(values[4]! as double), WireReason.none);
        expect(
          writer.writeDecimal128(values[5]! as Decimal128),
          WireReason.none,
        );
        expect(writer.writeDecimal64(values[6]! as Decimal64), WireReason.none);
        expect(writer.writeDecimal32(values[7]! as Decimal32), WireReason.none);
        expect(bytesToHex(writer.toBytes()), bytesToHex(mutated));
      }
    }
  });

  test('JSON: random numeric texts are accepted only in the one form the writer writes', () {
    final random = Random(33);
    const alphabet = '0123456789012345678901234567890.-+eE';
    for (final kind in _kinds) {
      final codec = kindCodec(kind)!;
      var accepted = 0;
      for (var i = 0; i < 20000; i++) {
        final length = 1 + random.nextInt(14);
        final text = String.fromCharCodes([
          for (var j = 0; j < length; j++)
            alphabet.codeUnitAt(random.nextInt(alphabet.length)),
        ]);
        final read = codec.fromJson(Uint8List.fromList(utf8.encode(text)));
        if (read.value == null) {
          expect(read.reason, isNot(WireReason.none), reason: '$kind $text');
          continue;
        }
        accepted++;
        final written = codec.toJson(read.value!);
        expect(written.reason, WireReason.none, reason: '$kind $text');
        expect(
          utf8.decode(written.bytes!),
          text,
          reason: '$kind accepted a second form of the value',
        );
      }
      expect(
        accepted,
        greaterThan(0),
        reason: '$kind: the fuzz reached no accepted text',
      );
    }
  });

  test('JSON: mutations of canonical texts are refused or identical', () {
    final random = Random(34);
    const mutations = [
      '0',
      '1',
      '9',
      '.',
      '-',
      '+',
      'e',
      'E',
      ' ',
      '"',
      '\u0000',
      'é',
    ];
    for (final kind in _kinds) {
      final codec = kindCodec(kind)!;
      for (var i = 0; i < 4000; i++) {
        final canonical = _canonicalText(kind, random);
        final position = random.nextInt(canonical.length + 1);
        final piece = mutations[random.nextInt(mutations.length)];
        final text = switch (random.nextInt(3)) {
          0 =>
            canonical.substring(0, position) +
                piece +
                canonical.substring(position),
          1 => canonical.replaceRange(
            min(position, canonical.length - 1),
            min(position, canonical.length - 1) + 1,
            piece,
          ),
          _ =>
            canonical.substring(0, min(position, canonical.length - 1)) +
                canonical.substring(min(position + 1, canonical.length)),
        };
        final read = codec.fromJson(Uint8List.fromList(utf8.encode(text)));
        if (read.value == null) {
          continue;
        }
        final written = codec.toJson(read.value!);
        expect(
          utf8.decode(written.bytes!),
          text,
          reason: '$kind accepted a second form of the value',
        );
      }
    }
  });
}

String _canonicalText(String kind, Random random) {
  final writer = JsonWriter();
  switch (kind) {
    case 'int8':
      writer.writeInt8(random.nextInt(256) - 128);
    case 'int16':
      writer.writeInt16(random.nextInt(65536) - 32768);
    case 'int32':
      writer.writeInt32(random.nextInt(1 << 32) - (1 << 31));
    case 'int64':
      writer.writeInt64(
        (random.nextInt(1 << 32) << 31) - (random.nextInt(1 << 30) << 20),
      );
    case 'duration':
      writer.writeDuration(
        Duration(microseconds: random.nextInt(1 << 32) * 977),
      );
    case 'uint8':
      writer.writeUint8(random.nextInt(256));
    case 'uint16':
      writer.writeUint16(random.nextInt(65536));
    case 'uint32':
      writer.writeUint32(random.nextInt(1 << 32));
    case 'uint64':
      writer.writeUint64(
        Uint64.fromBits(
          (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32),
        ),
      );
    case 'int128':
      writer.writeInt128(
        Int128.fromParts(
          random.nextInt(1 << 32) - (1 << 31),
          random.nextInt(1 << 32),
        ),
      );
    case 'uint128':
      writer.writeUint128(
        Uint128.fromParts(random.nextInt(1 << 32), random.nextInt(1 << 32)),
      );
    case 'binary16':
      writer.writeBinary16(Float16.fromBits(random.nextInt(0x7c00)));
    case 'binary32':
      writer.writeBinary32(Float32.fromBits(random.nextInt(0x7f800000)));
    case 'binary64':
      writer.writeBinary64(
        random.nextDouble() * pow(10, random.nextInt(40) - 20),
      );
    case 'binary128':
      writer.writeBinary128(
        Float128.fromParts(
          random.nextInt(0x7fff0000) << 32,
          random.nextInt(1 << 32),
        ),
      );
    case 'decimal32':
      writer.writeDecimal32(
        Decimal32.fromDatum(
          negative: random.nextBool(),
          coefficient: BigInt.from(1 + random.nextInt(9999998)),
          exponent: random.nextInt(60) - 30,
        ),
      );
    case 'decimal64':
      writer.writeDecimal64(
        Decimal64.fromDatum(
          negative: random.nextBool(),
          coefficient: BigInt.from(1 + random.nextInt(1 << 32)),
          exponent: random.nextInt(60) - 30,
        ),
      );
    default:
      writer.writeDecimal128(
        Decimal128.fromDatum(
          negative: random.nextBool(),
          coefficient:
              BigInt.from(1 + random.nextInt(1 << 32)) *
              BigInt.from(random.nextInt(1 << 30) + 1),
          exponent: random.nextInt(60) - 30,
        ),
      );
  }
  return writer.toText();
}
