// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Timings of the string, date and time, and list hot paths, run on the VM and on dart2wasm:
///
/// ```text
/// dart test benchmark/values_benchmark.dart
/// dart test -p chrome --compiler dart2wasm benchmark/values_benchmark.dart
/// ```
///
/// It prints nanoseconds per operation and asserts nothing about speed; the numbers are for
/// comparison between changes and between platforms, not a gate.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

const int _iterations = 100000;

/// Runs [body] [_iterations] times after a warm-up and returns nanoseconds per call.
double _measure(void Function() body, {int iterations = _iterations}) {
  for (var i = 0; i < iterations ~/ 4; i++) {
    body();
  }
  final stopwatch = Stopwatch()..start();
  for (var i = 0; i < iterations; i++) {
    body();
  }
  stopwatch.stop();
  return stopwatch.elapsedMicroseconds * 1000 / iterations;
}

void main() {
  const ascii = 'hello, world: twenty chars';
  const accented = 'héllo, wörld: twénty';
  final long = 'The quick brown fox jumps over the lazy dog. ' * 22;
  final datetime = OffsetDateTime.parse('2026-11-15T14:30:00.123456+05:30');
  final date = LocalDate.parse('2026-11-15');
  final time = LocalTime.parse('12:34:56.789012');
  final ints = [for (var i = 0; i < 1000; i++) i * 7919 % 100000];

  Uint8List msgPackString(String value) =>
      (MessagePackWriter()..writeString(value)).toBytes();
  Uint8List jsonString(String value) =>
      (JsonWriter()..writeString(value)).toBytes();
  Uint8List msgPackText(void Function(MessagePackWriter) write) {
    final writer = MessagePackWriter();
    write(writer);
    return writer.toBytes();
  }

  Uint8List jsonText(void Function(JsonWriter) write) {
    final writer = JsonWriter();
    write(writer);
    return writer.toBytes();
  }

  final intsMsgPack = msgPackText((w) {
    w.writeArrayHeader(ints.length);
    ints.forEach(w.writeInt32);
    w.endContainer();
  });
  final intsJson = jsonText((w) {
    w.writeArrayStart();
    ints.forEach(w.writeInt32);
    w.writeArrayEnd();
  });

  test('string, date and time, and list timings', () {
    final msgPackWriter = MessagePackWriter();
    final jsonWriter = JsonWriter();
    final results = <String, double>{};
    for (final entry in {
      'ascii (26 chars)': ascii,
      'accented (26 chars)': accented,
      'long ascii (990 chars)': long,
    }.entries) {
      final msgPackBytes = msgPackString(entry.value);
      final jsonBytes = jsonString(entry.value);
      results['msgpack write string, ${entry.key}'] = _measure(() {
        msgPackWriter
          ..clear()
          ..writeString(entry.value);
      });
      results['msgpack read string, ${entry.key}'] = _measure(
        () => MessagePackReader(msgPackBytes).readString(),
      );
      results['json write string, ${entry.key}'] = _measure(() {
        jsonWriter
          ..clear()
          ..writeString(entry.value);
      });
      results['json read string, ${entry.key}'] = _measure(
        () => JsonReader(jsonBytes).readString(),
      );
    }
    final datetimeMsgPack = msgPackText((w) => w.writeDateTime(datetime));
    final datetimeJson = jsonText((w) => w.writeDateTime(datetime));
    final dateJson = jsonText((w) => w.writeDate(date));
    final timeJson = jsonText((w) => w.writeTime(time));
    results['msgpack write datetime'] = _measure(() {
      msgPackWriter
        ..clear()
        ..writeDateTime(datetime);
    });
    results['msgpack read datetime'] = _measure(
      () => MessagePackReader(datetimeMsgPack).readDateTime(),
    );
    results['json write datetime'] = _measure(() {
      jsonWriter
        ..clear()
        ..writeDateTime(datetime);
    });
    results['json read datetime'] = _measure(
      () => JsonReader(datetimeJson).readDateTime(),
    );
    results['json write date'] = _measure(() {
      jsonWriter
        ..clear()
        ..writeDate(date);
    });
    results['json read date'] = _measure(() => JsonReader(dateJson).readDate());
    results['json write time'] = _measure(() {
      jsonWriter
        ..clear()
        ..writeTime(time);
    });
    results['json read time'] = _measure(() => JsonReader(timeJson).readTime());
    results['datetime toString'] = _measure(datetime.toString);
    results['datetime parse'] = _measure(
      () => OffsetDateTime.parse('2026-11-15T14:30:00.123456+05:30'),
    );
    results['msgpack write list of 1000 int32'] = _measure(() {
      msgPackWriter
        ..clear()
        ..writeArrayHeader(ints.length);
      ints.forEach(msgPackWriter.writeInt32);
      msgPackWriter.endContainer();
    }, iterations: 5000);
    results['msgpack read list of 1000 int32'] = _measure(() {
      final reader = MessagePackReader(intsMsgPack);
      final count = reader.readArrayHeader()!;
      for (var i = 0; i < count; i++) {
        reader.readInt32();
      }
      reader.endContainer();
    }, iterations: 5000);
    results['json write list of 1000 int32'] = _measure(() {
      jsonWriter
        ..clear()
        ..writeArrayStart();
      ints.forEach(jsonWriter.writeInt32);
      jsonWriter.writeArrayEnd();
    }, iterations: 5000);
    results['json read list of 1000 int32'] = _measure(() {
      final reader = JsonReader(intsJson);
      var more = reader.readArrayStart()!;
      while (more) {
        reader.readInt32();
        more = reader.readArrayNext()!;
      }
    }, iterations: 5000);

    final report = StringBuffer(
      'value timings, ns per operation ($_iterations iterations, lists 5000)\n',
    );
    results.forEach((name, nanoseconds) {
      report.writeln(
        '  ${name.padRight(46)} ${nanoseconds.toStringAsFixed(1).padLeft(11)} ns',
      );
    });
    expect(results.values.every((v) => v > 0), isTrue);
    print(report);
  });
}
