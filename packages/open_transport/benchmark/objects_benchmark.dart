// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Timings of the object, union and `json` tree paths on JSON and on MessagePack, run on the VM and
/// on dart2wasm:
///
/// ```text
/// dart test benchmark/objects_benchmark.dart
/// dart test -p chrome --compiler dart2wasm benchmark/objects_benchmark.dart
/// ```
///
/// The objects are the hand-written stand-ins for generated code in `test/support/hand_written.dart`.
/// It prints nanoseconds per operation and asserts nothing about speed; the numbers are for
/// comparison between changes and between platforms, not a gate.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import '../test/support/hand_written.dart';

const int _iterations = 100000;

/// Runs [body] [iterations] times after a warm-up and returns nanoseconds per call.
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

/// A tree of exactly 100 nodes: an object (1), nine arrays (9), and ten integers in each (90).
JsonValue _tree100() => JsonObject([
  for (var k = 0; k < 9; k++)
    MapEntry(
      'key$k',
      JsonArray([for (var i = 0; i < 10; i++) JsonInteger(k * 1000 + i)]),
    ),
]);

Uint8List _text(WireReason Function(JsonWriter) write) {
  final writer = JsonWriter();
  final reason = write(writer);
  if (reason != WireReason.none) {
    throw StateError('the benchmark value was refused: ${reason.code}');
  }
  return writer.toBytes();
}

Uint8List _pack(WireReason Function(MessagePackWriter) write) {
  final writer = MessagePackWriter();
  final reason = write(writer);
  if (reason != WireReason.none) {
    throw StateError('the benchmark value was refused: ${reason.code}');
  }
  return writer.toBytes();
}

void main() {
  final flat5 = Flat5(7, 'x', Float16.fromBits(0x3c00), 5, 'g');
  final wide20 = Wide20(
    [for (var i = 0; i < 10; i++) i * 1000003 - 5],
    [for (var i = 0; i < 10; i++) 'text $i'],
  );
  const circle = Circle('c', 5);
  final tree = _tree100();

  final flat5Json = _text((w) => writeFlat5(w, flat5));
  final wide20Json = _text((w) => writeWide20(w, wide20));
  final shapeJson = _text((w) => writeShape(w, circle));
  final treeJson = _text((w) => w.writeJsonValue(tree));
  final binary16Json = _text((w) => w.writeBinary16(flat5.delta));
  final flat5Pack = _pack((w) => writeFlat5MsgPack(w, flat5));
  final wide20Pack = _pack((w) => writeWide20MsgPack(w, wide20));
  final shapePack = _pack((w) => writeShapeMsgPack(w, circle));
  final treePack = _pack((w) => w.writeJsonValue(tree));
  final binary16Pack = _pack((w) => w.writeBinary16(flat5.delta));

  test('object, union and tree timings', () {
    final writer = JsonWriter();
    final packWriter = MessagePackWriter();
    final results = <String, double>{
      'write Flat5 (5 members)': _measure(() {
        writer.clear();
        writeFlat5(writer, flat5);
      }),
      'read Flat5 (5 members)': _measure(
        () => readFlat5(JsonReader(flat5Json)),
      ),
      'write Wide20 (20 members)': _measure(() {
        writer.clear();
        writeWide20(writer, wide20);
      }),
      // Flat5 holds a binary16, whose text goes through the exact big-integer algorithm (S4a-7).
      'write one binary16 (inside Flat5)': _measure(() {
        writer
          ..clear()
          ..writeBinary16(flat5.delta);
      }),
      'read one binary16 (inside Flat5)': _measure(
        () => JsonReader(binary16Json).readBinary16(),
      ),
      'read Wide20 (20 members)': _measure(
        () => readWide20(JsonReader(wide20Json)),
      ),
      'write union Shape (circle)': _measure(() {
        writer.clear();
        writeShape(writer, circle);
      }),
      'read union Shape (circle)': _measure(
        () => readShape(JsonReader(shapeJson)),
      ),
      'write json tree (100 nodes)': _measure(() {
        writer
          ..clear()
          ..writeJsonValue(tree);
      }, iterations: 20000),
      'read json tree (100 nodes)': _measure(
        () => JsonReader(treeJson).readJsonValue(),
        iterations: 20000,
      ),
      'write Flat5 (MessagePack)': _measure(() {
        packWriter.clear();
        writeFlat5MsgPack(packWriter, flat5);
      }),
      'read Flat5 (MessagePack)': _measure(
        () => readFlat5MsgPack(MessagePackReader(flat5Pack)),
      ),
      'write one binary16 (MessagePack)': _measure(() {
        packWriter
          ..clear()
          ..writeBinary16(flat5.delta);
      }),
      'read one binary16 (MessagePack)': _measure(
        () => MessagePackReader(binary16Pack).readBinary16(),
      ),
      'write Wide20 (MessagePack)': _measure(() {
        packWriter.clear();
        writeWide20MsgPack(packWriter, wide20);
      }),
      'read Wide20 (MessagePack)': _measure(
        () => readWide20MsgPack(MessagePackReader(wide20Pack)),
      ),
      'write union Shape (MessagePack)': _measure(() {
        packWriter.clear();
        writeShapeMsgPack(packWriter, circle);
      }),
      'read union Shape (MessagePack)': _measure(
        () => readShapeMsgPack(MessagePackReader(shapePack)),
      ),
      'write json tree (MessagePack)': _measure(() {
        packWriter
          ..clear()
          ..writeJsonValue(tree);
      }, iterations: 20000),
      'read json tree (MessagePack)': _measure(
        () => MessagePackReader(treePack).readJsonValue(),
        iterations: 20000,
      ),
      // The platform's own JSON for the same text, as a yardstick only (it is never on the wire path).
      'jsonDecode of the 100-node tree (yardstick)': _measure(
        () => jsonDecode(utf8.decode(treeJson)),
        iterations: 20000,
      ),
    };
    final report = StringBuffer(
      'object timings, ns per operation ($_iterations iterations, trees 20000)\n'
      '  JSON bytes: Flat5 ${flat5Json.length}, Wide20 ${wide20Json.length}, '
      'Shape ${shapeJson.length}, tree ${treeJson.length}\n'
      '  MessagePack bytes: Flat5 ${flat5Pack.length}, Wide20 ${wide20Pack.length}, '
      'Shape ${shapePack.length}, tree ${treePack.length}\n',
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
