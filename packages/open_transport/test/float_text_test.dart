// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport/src/serialization/binary_format.dart';
import 'package:test/test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

/// The digits and the position of the point of a canonical text, so that two texts can be compared
/// without their layout: the value is `0.DIGITS * 10^point`.
({String digits, int point}) _normalize(String text) {
  var rest = text.startsWith('-') ? text.substring(1) : text;
  var exponent = 0;
  final e = rest.indexOf(RegExp('[eE]'));
  if (e >= 0) {
    exponent = int.parse(rest.substring(e + 1));
    rest = rest.substring(0, e);
  }
  final dot = rest.indexOf('.');
  final integer = dot < 0 ? rest : rest.substring(0, dot);
  final fraction = dot < 0 ? '' : rest.substring(dot + 1);
  var digits = integer + fraction;
  var point = integer.length + exponent;
  while (digits.startsWith('0') && digits.length > 1) {
    digits = digits.substring(1);
    point--;
  }
  digits = digits.replaceFirst(RegExp(r'0+$'), '');
  return (digits: digits.isEmpty ? '0' : digits, point: point);
}

void main() {
  test(
    'binary16: every finite pattern round trips through its canonical text',
    () {
      final reader = JsonNumberReader();
      var checked = 0;
      for (var bits = 0; bits < 0x10000; bits++) {
        final value = Float16.fromBits(bits);
        if (!value.isFinite) {
          continue;
        }
        final text = value.toString();
        final back = reader.parseBinary16(_bytes(text));
        expect(
          back,
          value,
          reason: 'bits ${bits.toRadixString(16)} text $text',
        );
        checked++;
      }
      expect(checked, 63488);
    },
  );

  test('binary16: every text is the shortest that reads back, and the nearest of that length', () {
    for (var bits = 1; bits < 0x7c00; bits++) {
      _expectShortest(BinaryFormat.binary16, BigInt.from(bits));
    }
  });

  test('binary32, binary64 and binary128: random texts are the shortest and the nearest', () {
    final random = Random(20261204);
    BigInt randomBits(int width) {
      var value = BigInt.zero;
      for (var i = 0; i < width; i += 32) {
        value = (value << 32) | BigInt.from(random.nextInt(1 << 32));
      }
      return value & ((BigInt.one << width) - BigInt.one);
    }

    for (final format in [
      BinaryFormat.binary32,
      BinaryFormat.binary64,
      BinaryFormat.binary128,
    ]) {
      final width = format.precision + format.exponentBits;
      var checked = 0;
      while (checked < 1500) {
        final bits = randomBits(width) & ~(BigInt.one << format.signShift);
        if (!format.isFinite(bits) || bits == BigInt.zero) {
          continue;
        }
        _expectShortest(format, bits);
        checked++;
      }
    }
  });

  test('binary64: the digits are those of the runtime formatter, over random patterns', () {
    final random = Random(20261201);
    final reader = JsonNumberReader();
    final writer = JsonWriter();
    final data = ByteData(8);
    var checked = 0;
    for (var i = 0; i < 30000; i++) {
      final high = random.nextInt(1 << 32);
      final low = random.nextInt(1 << 32);
      data
        ..setUint32(0, high)
        ..setUint32(4, low);
      final value = data.getFloat64(0);
      if (!value.isFinite) {
        continue;
      }
      writer.clear();
      expect(writer.writeBinary64(value), WireReason.none);
      final text = writer.toText();
      final mine = _normalize(text);
      final theirs = _normalize(value.abs().toString());
      expect(mine.digits, theirs.digits, reason: 'bits $high $low text $text');
      expect(mine.point, theirs.point, reason: 'bits $high $low text $text');
      final back = reader.parseBinary64(_bytes(text));
      expect(back, isNotNull, reason: text);
      expect(
        back!.toString() == value.toString() || (back == 0 && value == 0),
        isTrue,
        reason: text,
      );
      checked++;
    }
    expect(checked, greaterThan(29000));
  });

  test('binary32: random patterns round trip and the text is no longer than the exact digits need', () {
    final random = Random(20261202);
    final reader = JsonNumberReader();
    for (var i = 0; i < 20000; i++) {
      final value = Float32.fromBits(random.nextInt(1 << 32));
      if (!value.isFinite) {
        continue;
      }
      final text = value.toString();
      expect(reader.parseBinary32(_bytes(text)), value, reason: text);
      expect(
        _normalize(text).digits.length,
        lessThanOrEqualTo(9),
        reason: text,
      );
    }
  });

  test(
    'binary128: random patterns round trip and the text has at most 36 digits',
    () {
      final random = Random(20261203);
      final reader = JsonNumberReader();
      for (var i = 0; i < 3000; i++) {
        final value = Float128.fromParts(
          (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32),
          (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32),
        );
        if (!value.isFinite) {
          continue;
        }
        final text = value.toString();
        expect(reader.parseBinary128(_bytes(text)), value, reason: text);
        expect(
          _normalize(text).digits.length,
          lessThanOrEqualTo(36),
          reason: text,
        );
      }
    },
  );

  test('the worked examples of number-text.md section 3.4', () {
    expect(Float16.fromBits(0x7bff).toString(), '65500');
    expect(Float16.fromBits(0x0001).toString(), '6e-8');
    expect(Float16.fromBits(0x03ff).toString(), '0.000061');
    expect(Float16.fromBits(0x0400).toString(), '0.00006104');
    expect(Float32.fromBits(0x3dcccccd).toString(), '0.1');
    expect(Float32.fromBits(0x4b800000).toString(), '16777216');
    expect(Float32.fromBits(0x7f7fffff).toString(), '3.4028235e+38');
    expect(Float32.fromBits(0x00000001).toString(), '1e-45');
    expect(Float32.fromBits(0x00800000).toString(), '1.1754944e-38');
    expect(Float128.fromDoubleExact(1.5).toString(), '1.5');
    expect(Float128.parse('6e-4966').toString(), '6e-4966');
    expect(
      Float128.parse('1.189731495357231765085759326628007e+4932').toString(),
      '1.189731495357231765085759326628007e+4932',
    );
  });

  test(
    'texts that denote a value but are not its canonical text are refused',
    () {
      final reader = JsonNumberReader();
      // 65504 is the value of binary16 max, whose text is 65500.
      expect(reader.parseBinary16(_bytes('65504')), isNull);
      expect(reader.reason, WireReason.nonCanonicalText);
      expect(reader.parseBinary16(_bytes('65520')), isNull);
      expect(reader.reason, WireReason.range);
      expect(reader.parseBinary32(_bytes('16777217')), isNull);
      expect(reader.reason, WireReason.nonCanonicalText);
      expect(reader.parseBinary64(_bytes('1e+309')), isNull);
      expect(reader.reason, WireReason.range);
      expect(reader.parseBinary64(_bytes('1e-400')), isNull);
      expect(reader.reason, WireReason.nonCanonicalText);
      expect(reader.parseBinary64(_bytes('-0')), isNotNull);
      expect(reader.parseBinary64(_bytes('-0'))!.isNegative, isTrue);
      expect(reader.parseBinary64(_bytes('1.0')), isNull);
      expect(reader.parseBinary64(_bytes('1E+21')), isNull);
      expect(reader.parseBinary64(_bytes(' 1')), isNull);
      expect(reader.reason, WireReason.syntax);
    },
  );

  test('conversions: exact and lossy are named apart', () {
    expect(Float16.fromDoubleExact(1.5).toDouble(), 1.5);
    expect(Float16.fromDoubleExact(-0.0).isNegativeZero, isTrue);
    expect(() => Float16.fromDoubleExact(0.1), throwsA(isA<WireException>()));
    expect(
      () => Float16.fromDoubleExact(double.nan),
      throwsA(isA<WireException>()),
    );
    expect(() => Float32.fromDoubleExact(0.1), throwsA(isA<WireException>()));
    expect(Float32.fromDoubleRounded(0.1).bits, 0x3dcccccd);
    expect(Float32.fromDoubleExact(0.5).toDouble(), 0.5);
    expect(Float128.fromDoubleExact(0.1).toDoubleRounded(), 0.1);
    expect(Float128.parse('0.1').toDoubleRounded(), 0.1);
    expect(
      Float128.parse('-1e+4000').toDoubleRounded(),
      double.negativeInfinity,
    );
    expect(Float16.fromBits(0x0001).isSubnormal, isTrue);
    expect(Float16.fromBits(0x0001).toDouble(), pow(2, -24));
    expect(Float16.fromBits(0x7bff).toDouble(), 65504);
  });

  test(
    'negative zero is carried, NaN and infinities are refused on both wires',
    () {
      final writer = MessagePackWriter();
      expect(writer.writeBinary64(-0.0), WireReason.none);
      expect(
        writer.toBytes(),
        Uint8List.fromList([0xcb, 0x80, 0, 0, 0, 0, 0, 0, 0]),
      );
      expect(writer.writeBinary64(double.nan), WireReason.nonFinite);
      expect(writer.writeBinary64(double.infinity), WireReason.nonFinite);
      final json = JsonWriter();
      expect(json.writeBinary64(-0.0), WireReason.none);
      expect(json.toText(), '-0');
      expect(
        json.writeBinary32(Float32.fromBits(0x7fc00000)),
        WireReason.nonFinite,
      );
      expect(
        json.writeBinary16(Float16.fromBits(0xfc00)),
        WireReason.nonFinite,
      );
      expect(
        json.writeBinary128(Float128.fromParts(0x7fff000000000000, 0)),
        WireReason.nonFinite,
      );
    },
  );
}

/// Proves the text of the positive finite pattern [bits] is the shortest digit string that reads
/// back to [bits], and the one nearest to the value among the digit strings of that length, with
/// the exact rounding of `BinaryFormat.roundRational` (a different algorithm from the one that
/// produced the text).
void _expectShortest(BinaryFormat format, BigInt bits) {
  final text = format.format(bits);
  final shown = _normalize(text);
  final k = shown.digits.length;
  final parts = format.decompose(bits);
  final valueNum = parts.exponent >= 0
      ? parts.significand << parts.exponent
      : parts.significand;
  final valueDen = parts.exponent >= 0
      ? BigInt.one
      : BigInt.one << -parts.exponent;

  bool reads(BigInt mantissa, int unit) {
    final num = unit >= 0 ? mantissa * BigInt.from(10).pow(unit) : mantissa;
    final den = unit >= 0 ? BigInt.one : BigInt.from(10).pow(-unit);
    return format.roundRational(num, den) == bits;
  }

  // The candidates of length [length]: the integers just below and above the value at the unit
  // 10^(point - length).
  List<BigInt> neighbours(int length) {
    final unit = shown.point - length;
    final scaledNum = unit >= 0
        ? valueNum
        : valueNum * BigInt.from(10).pow(-unit);
    final scaledDen = unit >= 0
        ? valueDen * BigInt.from(10).pow(unit)
        : valueDen;
    final floor = scaledNum ~/ scaledDen;
    return [floor, floor + BigInt.one];
  }

  final chosen = BigInt.parse(shown.digits);
  final unit = shown.point - k;
  expect(
    reads(chosen, unit),
    isTrue,
    reason: '$text does not read back to ${bits.toRadixString(16)}',
  );
  if (k > 1) {
    for (final candidate in neighbours(k - 1)) {
      expect(
        reads(candidate, shown.point - (k - 1)),
        isFalse,
        reason:
            '$text has a shorter reading $candidate (bits ${bits.toRadixString(16)})',
      );
    }
  }
  // No other k-digit candidate that reads back is nearer to the value.
  for (final candidate in neighbours(k)) {
    if (candidate != chosen &&
        candidate >= BigInt.from(10).pow(k - 1) &&
        reads(candidate, unit)) {
      final nearer = _compareDistance(
        candidate,
        chosen,
        unit,
        valueNum,
        valueDen,
      );
      expect(
        nearer >= 0,
        isTrue,
        reason: '$text: $candidate is nearer than $chosen',
      );
      if (nearer == 0) {
        expect(
          chosen.isEven,
          isTrue,
          reason: '$text: a tie must go to the even digit',
        );
      }
    }
  }
}

/// Compares `|a - value|` with `|b - value|` for the candidates `a * 10^unit` and `b * 10^unit`:
/// negative when a is nearer, zero on a tie, positive when b is nearer.
int _compareDistance(
  BigInt a,
  BigInt b,
  int unit,
  BigInt valueNum,
  BigInt valueDen,
) {
  final scaleNum = unit >= 0 ? BigInt.from(10).pow(unit) : BigInt.one;
  final scaleDen = unit >= 0 ? BigInt.one : BigInt.from(10).pow(-unit);
  BigInt gap(BigInt m) => (m * scaleNum * valueDen - valueNum * scaleDen).abs();
  return gap(a).compareTo(gap(b));
}
