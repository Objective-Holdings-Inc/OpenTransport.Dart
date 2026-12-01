import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';

/// The bytes of a lowercase hex string.
Uint8List hexToBytes(String hex) {
  final bytes = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return bytes;
}

/// The lowercase hex of [bytes].
String bytesToHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The 64-bit `int` pattern of a hex string of at most 16 digits.
int hexToPattern(String hex) =>
    BigInt.parse(hex, radix: 16).toSigned(64).toInt();

/// A read: the value, or the reason it was refused.
typedef ReadResult = ({Object? value, WireReason reason});

/// What the runner needs to run a vector of one kind: how to build the typed value from the
/// vector's language-neutral value, how to write and read it on both wires, and how to compare.
final class KindCodec {
  /// Creates the codec of one kind.
  const KindCodec({
    required this.parse,
    required this.writeMsgPack,
    required this.readMsgPack,
    required this.writeJson,
    required this.readJson,
    this.same = _equal,
  });

  /// The typed value of the vector's `value` object.
  final Object Function(Map<String, Object?> value) parse;

  /// Writes to MessagePack; the reason is none on success.
  final WireReason Function(MessagePackWriter writer, Object value)
  writeMsgPack;

  /// Reads one value from a MessagePack reader (without the trailing check).
  final Object? Function(MessagePackReader reader) readMsgPack;

  /// Writes to JSON; the reason is none on success.
  final WireReason Function(JsonNumberWriter writer, Object value) writeJson;

  /// Reads one value from the bytes of one JSON value.
  final Object? Function(JsonNumberReader reader, Uint8List json) readJson;

  /// Whether two values are the same datum or the same bits.
  final bool Function(Object a, Object b) same;

  static bool _equal(Object a, Object b) => a == b;

  /// The bytes the codec writes for [value], or the reason it refuses.
  ({Uint8List? bytes, WireReason reason}) toMsgPack(Object value) {
    final writer = MessagePackWriter();
    final reason = writeMsgPack(writer, value);
    return (
      bytes: reason == WireReason.none ? writer.toBytes() : null,
      reason: reason,
    );
  }

  /// The text the codec writes for [value], or the reason it refuses.
  ({Uint8List? bytes, WireReason reason}) toJson(Object value) {
    final writer = JsonNumberWriter();
    final reason = writeJson(writer, value);
    return (
      bytes: reason == WireReason.none ? writer.toBytes() : null,
      reason: reason,
    );
  }

  /// Reads a whole MessagePack body: one value, then the end of the input.
  ReadResult fromMsgPack(Uint8List bytes) {
    final reader = MessagePackReader(bytes);
    final value = readMsgPack(reader);
    if (value == null) {
      return (value: null, reason: reader.reason);
    }
    final reason = reader.finish();
    return reason == WireReason.none
        ? (value: value, reason: reason)
        : (value: null, reason: reason);
  }

  /// Reads the bytes of one JSON value.
  ReadResult fromJson(Uint8List bytes) {
    final reader = JsonNumberReader();
    final value = readJson(reader, bytes);
    return (
      value: value,
      reason: value == null ? reader.reason : WireReason.none,
    );
  }
}

BigInt _int(Map<String, Object?> value) =>
    BigInt.parse(value['int']! as String);

BigInt _bits(Map<String, Object?> value) =>
    BigInt.parse(value['bits']! as String, radix: 16);

int _low(BigInt value) => value.toSigned(64).toInt();

int _high(BigInt value) => (value >> 64).toSigned(64).toInt();

final ByteData _scratch = ByteData(8);

int _doubleBits(double value) {
  _scratch.setFloat64(0, value);
  return _scratch.getInt64(0);
}

bool _sameDouble(Object a, Object b) =>
    _doubleBits(a as double) == _doubleBits(b as double);

KindCodec _narrowSigned(
  WireReason Function(MessagePackWriter, int) write,
  int? Function(MessagePackReader) read,
  WireReason Function(JsonNumberWriter, int) writeText,
  int? Function(JsonNumberReader, Uint8List) readText,
) => KindCodec(
  parse: (v) => _int(v).toInt(),
  writeMsgPack: (w, v) => write(w, v as int),
  readMsgPack: read,
  writeJson: (w, v) => writeText(w, v as int),
  readJson: readText,
);

DecimalDatum _datumOf(Map<String, Object?> value) => (
  negative: (value['sign']! as int) == 1,
  coefficient: BigInt.parse(value['coefficient']! as String),
  exponent: value['exponent']! as int,
);

/// The datum of a decimal vector value: a sign, a coefficient and an exponent.
typedef DecimalDatum = ({bool negative, BigInt coefficient, int exponent});

/// The datum of an operand or result in a decimal vector.
DecimalDatum decimalDatum(Map<String, Object?> value) => _datumOf(value);

/// The decimal128 of a decimal vector value.
Decimal128 decimal128Of(Map<String, Object?> value) {
  if (value.containsKey('bits')) {
    final bits = _bits(value);
    return Decimal128.fromBits(_high(bits), _low(bits));
  }
  final datum = _datumOf(value);
  return Decimal128.fromDatum(
    negative: datum.negative,
    coefficient: datum.coefficient,
    exponent: datum.exponent,
  );
}

/// The codec of the numeric slot kind [kind], or null when this package has none.
KindCodec? kindCodec(String kind) => _codecs[kind];

final Map<String, KindCodec> _codecs = {
  'int8': _narrowSigned(
    (w, v) => w.writeInt8(v),
    (r) => r.readInt8(),
    (w, v) => w.writeInt8(v),
    (r, j) => r.parseInt8(j),
  ),
  'int16': _narrowSigned(
    (w, v) => w.writeInt16(v),
    (r) => r.readInt16(),
    (w, v) => w.writeInt16(v),
    (r, j) => r.parseInt16(j),
  ),
  'int32': _narrowSigned(
    (w, v) => w.writeInt32(v),
    (r) => r.readInt32(),
    (w, v) => w.writeInt32(v),
    (r, j) => r.parseInt32(j),
  ),
  'int64': KindCodec(
    parse: (v) => _int(v).toInt(),
    writeMsgPack: (w, v) {
      w.writeInt64(v as int);
      return WireReason.none;
    },
    readMsgPack: (r) => r.readInt64(),
    writeJson: (w, v) {
      w.writeInt64(v as int);
      return WireReason.none;
    },
    readJson: (r, j) => r.parseInt64(j),
  ),
  'duration': KindCodec(
    parse: (v) => Duration(microseconds: _int(v).toInt()),
    writeMsgPack: (w, v) {
      w.writeDuration(v as Duration);
      return WireReason.none;
    },
    readMsgPack: (r) => r.readDuration(),
    writeJson: (w, v) {
      w.writeDuration(v as Duration);
      return WireReason.none;
    },
    readJson: (r, j) => r.parseDuration(j),
  ),
  'uint8': _narrowSigned(
    (w, v) => w.writeUint8(v),
    (r) => r.readUint8(),
    (w, v) => w.writeUint8(v),
    (r, j) => r.parseUint8(j),
  ),
  'uint16': _narrowSigned(
    (w, v) => w.writeUint16(v),
    (r) => r.readUint16(),
    (w, v) => w.writeUint16(v),
    (r, j) => r.parseUint16(j),
  ),
  'uint32': _narrowSigned(
    (w, v) => w.writeUint32(v),
    (r) => r.readUint32(),
    (w, v) => w.writeUint32(v),
    (r, j) => r.parseUint32(j),
  ),
  'uint64': KindCodec(
    parse: (v) => Uint64.fromBigInt(_int(v)),
    writeMsgPack: (w, v) {
      w.writeUint64(v as Uint64);
      return WireReason.none;
    },
    readMsgPack: (r) => r.readUint64(),
    writeJson: (w, v) {
      w.writeUint64(v as Uint64);
      return WireReason.none;
    },
    readJson: (r, j) => r.parseUint64(j),
  ),
  'int128': KindCodec(
    parse: (v) => Int128.fromBigInt(_int(v)),
    writeMsgPack: (w, v) {
      w.writeInt128(v as Int128);
      return WireReason.none;
    },
    readMsgPack: (r) => r.readInt128(),
    writeJson: (w, v) {
      w.writeInt128(v as Int128);
      return WireReason.none;
    },
    readJson: (r, j) => r.parseInt128(j),
  ),
  'uint128': KindCodec(
    parse: (v) => Uint128.fromBigInt(_int(v)),
    writeMsgPack: (w, v) {
      w.writeUint128(v as Uint128);
      return WireReason.none;
    },
    readMsgPack: (r) => r.readUint128(),
    writeJson: (w, v) {
      w.writeUint128(v as Uint128);
      return WireReason.none;
    },
    readJson: (r, j) => r.parseUint128(j),
  ),
  'binary16': KindCodec(
    parse: (v) => Float16.fromBits(_low(_bits(v))),
    writeMsgPack: (w, v) => w.writeBinary16(v as Float16),
    readMsgPack: (r) => r.readBinary16(),
    writeJson: (w, v) => w.writeBinary16(v as Float16),
    readJson: (r, j) => r.parseBinary16(j),
  ),
  'binary32': KindCodec(
    parse: (v) => Float32.fromBits(_low(_bits(v))),
    writeMsgPack: (w, v) => w.writeBinary32(v as Float32),
    readMsgPack: (r) => r.readBinary32(),
    writeJson: (w, v) => w.writeBinary32(v as Float32),
    readJson: (r, j) => r.parseBinary32(j),
  ),
  'binary64': KindCodec(
    parse: (v) {
      final data = ByteData(8)..setInt64(0, _low(_bits(v)));
      return data.getFloat64(0);
    },
    writeMsgPack: (w, v) => w.writeBinary64(v as double),
    readMsgPack: (r) => r.readBinary64(),
    writeJson: (w, v) => w.writeBinary64(v as double),
    readJson: (r, j) => r.parseBinary64(j),
    same: _sameDouble,
  ),
  'binary128': KindCodec(
    parse: (v) {
      final bits = _bits(v);
      return Float128.fromParts(_high(bits), _low(bits));
    },
    writeMsgPack: (w, v) => w.writeBinary128(v as Float128),
    readMsgPack: (r) => r.readBinary128(),
    writeJson: (w, v) => w.writeBinary128(v as Float128),
    readJson: (r, j) => r.parseBinary128(j),
  ),
  'decimal32': KindCodec(
    parse: (v) {
      if (v.containsKey('bits')) {
        return Decimal32.fromBits(_low(_bits(v)));
      }
      final d = _datumOf(v);
      return Decimal32.fromDatum(
        negative: d.negative,
        coefficient: d.coefficient,
        exponent: d.exponent,
      );
    },
    writeMsgPack: (w, v) => w.writeDecimal32(v as Decimal32),
    readMsgPack: (r) => r.readDecimal32(),
    writeJson: (w, v) => w.writeDecimal32(v as Decimal32),
    readJson: (r, j) => r.parseDecimal32(j),
    same: (a, b) => (a as Decimal32).sameDatum(b as Decimal32),
  ),
  'decimal64': KindCodec(
    parse: (v) {
      if (v.containsKey('bits')) {
        return Decimal64.fromBits(_low(_bits(v)));
      }
      final d = _datumOf(v);
      return Decimal64.fromDatum(
        negative: d.negative,
        coefficient: d.coefficient,
        exponent: d.exponent,
      );
    },
    writeMsgPack: (w, v) => w.writeDecimal64(v as Decimal64),
    readMsgPack: (r) => r.readDecimal64(),
    writeJson: (w, v) => w.writeDecimal64(v as Decimal64),
    readJson: (r, j) => r.parseDecimal64(j),
    same: (a, b) => (a as Decimal64).sameDatum(b as Decimal64),
  ),
  'decimal128': KindCodec(
    parse: decimal128Of,
    writeMsgPack: (w, v) => w.writeDecimal128(v as Decimal128),
    readMsgPack: (r) => r.readDecimal128(),
    writeJson: (w, v) => w.writeDecimal128(v as Decimal128),
    readJson: (r, j) => r.parseDecimal128(j),
    same: (a, b) => (a as Decimal128).sameDatum(b as Decimal128),
  ),
};
