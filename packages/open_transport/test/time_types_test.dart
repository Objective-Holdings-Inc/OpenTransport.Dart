// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-410 to 415: LocalDate, LocalTime and OffsetDateTime are our own value types over integer
// calendar arithmetic. `DateTime` is used here only as an independent oracle, never by the types.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

const int _microsecondsPerDay = 86400000000;

/// A UTC instant whose reading is inside years 1 to 9999 in every offset.
int _randomInstant(Random random) {
  final low =
      LocalDate.minValue.epochDays * _microsecondsPerDay + 840 * 60000000;
  final high =
      (LocalDate.maxValue.epochDays + 1) * _microsecondsPerDay - 840 * 60000000;
  final raw = (random.nextInt(1 << 32) << 28) | random.nextInt(1 << 28);
  return low + raw % (high - low);
}

String _pad(int value, int width) => value.toString().padLeft(width, '0');

({OffsetDateTime? value, WireReason reason}) _readMsgPack(String text) {
  final writer = MessagePackWriter()..writeString(text);
  final reader = MessagePackReader(writer.toBytes());
  final value = reader.readDateTime();
  return (value: value, reason: reader.reason);
}

({OffsetDateTime? value, WireReason reason}) _readJson(String text) {
  final reader = JsonReader(Uint8List.fromList(utf8.encode('"$text"')));
  final value = reader.readDateTime();
  return (value: value, reason: reader.reason);
}

void main() {
  test('every day of years 1 to 9999 matches the oracle calendar', () {
    final first = DateTime.utc(1).millisecondsSinceEpoch ~/ 86400000;
    final last = DateTime.utc(9999, 12, 31).millisecondsSinceEpoch ~/ 86400000;
    expect(LocalDate.minValue.epochDays, first);
    expect(LocalDate.maxValue.epochDays, last);
    for (var days = first; days <= last; days++) {
      final date = LocalDate.fromEpochDays(days);
      final oracle = DateTime.fromMillisecondsSinceEpoch(
        days * 86400000,
        isUtc: true,
      );
      if (date.year != oracle.year ||
          date.month != oracle.month ||
          date.day != oracle.day ||
          date.epochDays != days) {
        fail(
          'day $days: ${date.year}-${date.month}-${date.day} against $oracle',
        );
      }
    }
    expect(
      () => LocalDate.fromEpochDays(first - 1),
      throwsA(isA<WireException>()),
    );
    expect(
      () => LocalDate.fromEpochDays(last + 1),
      throwsA(isA<WireException>()),
    );
  });

  test(
    'the text of every thirteenth day parses back and is the canonical form',
    () {
      final first = LocalDate.minValue.epochDays;
      final last = LocalDate.maxValue.epochDays;
      for (var days = first; days <= last; days += 13) {
        final date = LocalDate.fromEpochDays(days);
        final text =
            '${_pad(date.year, 4)}-${_pad(date.month, 2)}-${_pad(date.day, 2)}';
        expect(date.toString(), text);
        expect(LocalDate.parse(text), date);
        final msgPack = (MessagePackWriter()..writeDate(date)).toBytes();
        expect(msgPack, [0xaa, ...ascii.encode(text)]);
        expect(MessagePackReader(msgPack).readDate(), date);
        final json = (JsonWriter()..writeDate(date)).toBytes();
        expect(utf8.decode(json), '"$text"');
        expect(JsonReader(json).readDate(), date);
      }
    },
  );

  test(
    'a date that does not exist is refused by the constructor and by the text',
    () {
      for (final fields in [
        (2026, 2, 29),
        (1900, 2, 29),
        (2100, 2, 29),
        (2026, 4, 31),
        (2026, 13, 1),
        (2026, 0, 1),
        (2026, 1, 0),
        (0, 1, 1),
        (10000, 1, 1),
        (-1, 1, 1),
      ]) {
        expect(
          () => LocalDate(fields.$1, fields.$2, fields.$3),
          throwsA(isA<WireException>()),
          reason: '$fields',
        );
      }
      expect(LocalDate(2000, 2, 29).toString(), '2000-02-29');
      expect(LocalDate(2024, 2, 29).toString(), '2024-02-29');
      for (final text in [
        '2026-02-29',
        '2026-11-31',
        '2026-13-01',
        '0000-01-01',
        '20261115',
        '2026-11-15T00:00:00.000000Z',
        '2026-11-15Z',
        '2026-1-15',
        '2026/11/15',
        '2026-11-15 ',
        '+026-11-15',
        '２０２６-11-15',
      ]) {
        expect(
          () => LocalDate.parse(text),
          throwsA(isA<WireException>()),
          reason: text,
        );
      }
    },
  );

  test('a time of day is whole microseconds, in range, and is the canonical text', () {
    final random = Random(21);
    final values = <int>[
      0,
      1,
      999999,
      1000000,
      86399999999,
      for (var i = 0; i < 20000; i++)
        ((random.nextInt(1 << 32) << 8) | random.nextInt(256)) %
            _microsecondsPerDay,
    ];
    for (final micros in values) {
      final time = LocalTime.fromMicrosecondOfDay(micros);
      expect(time.microsecondOfDay, micros);
      final text =
          '${_pad(time.hour, 2)}:${_pad(time.minute, 2)}:${_pad(time.second, 2)}.${_pad(time.microsecond, 6)}';
      expect(time.toString(), text);
      expect(LocalTime.parse(text), time);
      expect(
        LocalTime(time.hour, time.minute, time.second, time.microsecond),
        time,
      );
      final msgPack = (MessagePackWriter()..writeTime(time)).toBytes();
      expect(msgPack, [0xaf, ...ascii.encode(text)]);
      expect(MessagePackReader(msgPack).readTime(), time);
      expect(
        JsonReader((JsonWriter()..writeTime(time)).toBytes()).readTime(),
        time,
      );
    }
    expect(
      () => LocalTime.fromMicrosecondOfDay(_microsecondsPerDay),
      throwsA(isA<WireException>()),
    );
    expect(
      () => LocalTime.fromMicrosecondOfDay(-1),
      throwsA(isA<WireException>()),
    );
    expect(() => LocalTime(24, 0, 0), throwsA(isA<WireException>()));
    expect(() => LocalTime(0, 60, 0), throwsA(isA<WireException>()));
    expect(() => LocalTime(0, 0, 60), throwsA(isA<WireException>()));
    expect(() => LocalTime(0, 0, 0, 1000000), throwsA(isA<WireException>()));
    for (final text in [
      '24:00:00.000000',
      '23:59:60.000000',
      '09:60:00.000000',
      '09:30:00',
      '09:30:00.0',
      '09:30:00.0000000',
      '09:30:00.000000Z',
      '9:30:00.000000',
      '09-30-00.000000',
      '09:30:00,000000',
    ]) {
      expect(
        () => LocalTime.parse(text),
        throwsA(isA<WireException>()),
        reason: text,
      );
    }
  });

  test('a time finer than a microsecond is refused where it is built, never rounded', () {
    for (final nanos in [1, 999, 1500, 86399999999999]) {
      expect(
        () => LocalTime.fromNanosecondOfDay(BigInt.from(nanos)),
        throwsA(
          isA<WireException>().having(
            (e) => e.reason,
            'reason',
            WireReason.subMicrosecond,
          ),
        ),
        reason: '$nanos ns',
      );
    }
    expect(
      LocalTime.fromNanosecondOfDay(BigInt.from(1000)),
      LocalTime.fromMicrosecondOfDay(1),
    );
    for (final nanos in [-1000, 86400000000000]) {
      expect(
        () => LocalTime.fromNanosecondOfDay(BigInt.from(nanos)),
        throwsA(
          isA<WireException>().having(
            (e) => e.reason,
            'reason',
            WireReason.range,
          ),
        ),
      );
    }
    expect(
      () => OffsetDateTime.fromEpochNanoseconds(BigInt.from(1500), 0),
      throwsA(
        isA<WireException>().having(
          (e) => e.reason,
          'reason',
          WireReason.subMicrosecond,
        ),
      ),
    );
    expect(
      () => OffsetDateTime.fromEpochNanoseconds(BigInt.from(10).pow(30), 0),
      throwsA(
        isA<WireException>().having(
          (e) => e.reason,
          'reason',
          WireReason.range,
        ),
      ),
    );
    expect(
      OffsetDateTime.fromEpochNanoseconds(
        BigInt.from(1000),
        0,
      ).utcEpochMicroseconds,
      1,
    );
  });

  test('every offset from -14:00 to +14:00 writes and reads back, and the text is the oracle local reading', () {
    final random = Random(22);
    for (var offset = -840; offset <= 840; offset++) {
      for (var i = 0; i < 8; i++) {
        final utc = _randomInstant(random);
        final value = OffsetDateTime.fromEpochMicroseconds(utc, offset);
        final local = DateTime.fromMicrosecondsSinceEpoch(
          utc + offset * 60000000,
          isUtc: true,
        );
        final zone = offset == 0
            ? 'Z'
            : '${offset < 0 ? '-' : '+'}${_pad(offset.abs() ~/ 60, 2)}:${_pad(offset.abs() % 60, 2)}';
        final text =
            '${_pad(local.year, 4)}-${_pad(local.month, 2)}-${_pad(local.day, 2)}T${_pad(local.hour, 2)}:${_pad(local.minute, 2)}:${_pad(local.second, 2)}.${_pad(local.millisecond * 1000 + local.microsecond, 6)}$zone';
        expect(value.toString(), text);
        expect(
          OffsetDateTime.parse(text).sameDatum(value),
          isTrue,
          reason: text,
        );
        final msgPack = (MessagePackWriter()..writeDateTime(value)).toBytes();
        expect(msgPack.sublist(msgPack[0] == 0xd9 ? 2 : 1), ascii.encode(text));
        expect(_readMsgPack(text).value!.sameDatum(value), isTrue);
        expect(_readJson(text).value!.sameDatum(value), isTrue);
        final json = (JsonWriter()..writeDateTime(value)).toBytes();
        expect(utf8.decode(json), '"$text"');
        expect(value.localDate.toString(), text.substring(0, 10));
        expect(value.localTime.toString(), text.substring(11, 26));
        expect(
          OffsetDateTime.fromLocal(
            value.localDate,
            value.localTime,
            offset,
          ).sameDatum(value),
          isTrue,
        );
      }
    }
  });

  test('the instant range is years 1 to 9999 for the UTC instant and for the local reading', () {
    expect(
      OffsetDateTime.parse('0001-01-01T00:00:00.000000Z').toString(),
      '0001-01-01T00:00:00.000000Z',
    );
    expect(
      OffsetDateTime.parse('9999-12-31T23:59:59.999999Z').toString(),
      '9999-12-31T23:59:59.999999Z',
    );
    expect(
      OffsetDateTime.parse('0001-01-01T01:00:00.000000+01:00')
          .utcEpochMicroseconds,
      LocalDate.minValue.epochDays * _microsecondsPerDay,
    );
    expect(
      OffsetDateTime.parse('9999-12-31T23:59:59.999999+14:00').toString(),
      '9999-12-31T23:59:59.999999+14:00',
    );
    for (final text in [
      '0001-01-01T00:00:00.000000+01:00',
      '0001-01-01T00:59:59.999999+01:00',
      '9999-12-31T23:00:00.000000-01:00',
      '9999-12-31T23:59:59.999999-00:01',
    ]) {
      for (final read in [_readMsgPack(text), _readJson(text)]) {
        expect(read.value, isNull, reason: text);
        expect(read.reason, WireReason.range, reason: text);
      }
      expect(
        () => OffsetDateTime.parse(text),
        throwsA(
          isA<WireException>().having(
            (e) => e.reason,
            'reason',
            WireReason.range,
          ),
        ),
      );
    }
    final minUtc = LocalDate.minValue.epochDays * _microsecondsPerDay;
    final maxUtc = (LocalDate.maxValue.epochDays + 1) * _microsecondsPerDay - 1;
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(minUtc - 1, 0),
      throwsA(isA<WireException>()),
    );
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(maxUtc + 1, 0),
      throwsA(isA<WireException>()),
    );
    // The UTC instant is the first microsecond of year 1, but its reading at -01:00 is in year 0.
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(minUtc, -60),
      throwsA(isA<WireException>()),
    );
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(maxUtc, 60),
      throwsA(isA<WireException>()),
    );
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(0, 841),
      throwsA(isA<WireException>()),
    );
    expect(
      () => OffsetDateTime.fromEpochMicroseconds(0, -841),
      throwsA(isA<WireException>()),
    );
  });

  test('every other datetime spelling is non-canonical-text on both wires', () {
    for (final text in [
      '2026-11-15T14:30:00.000000',
      '2026-11-15T14:30:00.000000+00:00',
      '2026-11-15T14:30:00.000000-00:00',
      '2026-11-15T14:30:00.000000+14:01',
      '2026-11-15T14:30:00.000000+15:00',
      '2026-11-15T14:30:00.000000+05:60',
      '2026-11-15T14:30:00.000000+0530',
      '2026-11-15T14:30:00.000000+05',
      '2026-11-15T14:30:00Z',
      '2026-11-15T14:30:00.0000000Z',
      '2026-11-15T14:30:00.00000Z',
      '2026-11-15t14:30:00.000000Z',
      '2026-11-15T14:30:00.000000z',
      '2026-11-15 14:30:00.000000Z',
      '2026-11-15T24:00:00.000000Z',
      '2026-11-15T23:59:60.000000Z',
      '2026-11-15T23:60:00.000000Z',
      '20261115T143000.000000Z',
      '2026-W46-7T14:30:00.000000Z',
      '2026-319T14:30:00.000000Z',
      '2026-02-29T14:30:00.000000Z',
      '0000-01-01T00:00:00.000000Z',
      '2026-11-15',
      '14:30:00.000000',
      '',
      'Z',
    ]) {
      for (final read in [_readMsgPack(text), _readJson(text)]) {
        expect(read.value, isNull, reason: text);
        expect(read.reason, WireReason.nonCanonicalText, reason: text);
      }
      expect(
        () => OffsetDateTime.parse(text),
        throwsA(isA<WireException>()),
        reason: text,
      );
    }
  });

  test('a mutated datetime text is refused or is the same text again', () {
    final random = Random(23);
    const pool = '0123456789TZtz+-:. ';
    for (var i = 0; i < 40000; i++) {
      final value = OffsetDateTime.fromEpochMicroseconds(
        _randomInstant(random),
        random.nextInt(1681) - 840,
      );
      final canonical = value.toString();
      final at = random.nextInt(canonical.length);
      final mutated =
          canonical.substring(0, at) +
          pool[random.nextInt(pool.length)] +
          canonical.substring(at + 1);
      final read = _readJson(mutated).value;
      if (read != null) {
        expect(read.toString(), mutated, reason: mutated);
      }
    }
  });

  test('equality is by instant, sameDatum also compares the offset, and the order is by instant', () {
    final utc = OffsetDateTime.parse('2026-11-15T14:30:00.000000Z');
    final plus = OffsetDateTime.parse('2026-11-15T20:00:00.000000+05:30');
    final later = OffsetDateTime.parse('2026-11-15T14:30:00.000001Z');
    expect(utc, plus);
    expect(utc.hashCode, plus.hashCode);
    expect(utc.sameDatum(plus), isFalse);
    expect(
      utc.sameDatum(OffsetDateTime.parse('2026-11-15T14:30:00.000000Z')),
      isTrue,
    );
    expect(utc.compareTo(plus), 0);
    expect(utc.compareTo(later), lessThan(0));
    expect(later.compareTo(plus), greaterThan(0));
    expect(utc, isNot(later));
  });

  test('the DateTime adapter converts the instant and keeps the stated offset behaviour', () {
    final utc = DateTime.utc(2026, 11, 15, 14, 30, 0, 123, 456);
    final wire = utc.toWireDateTime();
    expect(wire.toString(), '2026-11-15T14:30:00.123456Z');
    expect(wire.toDartDateTimeUtc(), utc);
    final local = DateTime(2026, 11, 15, 14, 30, 0, 123, 456);
    final fromLocal = local.toWireDateTime();
    expect(fromLocal.utcEpochMicroseconds, local.microsecondsSinceEpoch);
    expect(fromLocal.offsetMinutes, local.timeZoneOffset.inMinutes);
    expect(
      OffsetDateTime.parse('2026-11-15T20:00:00.000000+05:30')
          .toDartDateTimeUtc(),
      DateTime.utc(2026, 11, 15, 14, 30),
    );
    expect(
      LocalDate(2026, 11, 15).toDartDateTimeUtc(),
      DateTime.utc(2026, 11, 15),
    );
    expect(utc.toWireDate(), LocalDate(2026, 11, 15));
    expect(
      () => DateTime.utc(10000).toWireDateTime(),
      throwsA(isA<WireException>()),
    );
  });
}
