// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Timings of the decimal hot paths, run on the VM and on dart2wasm:
///
/// ```text
/// dart test benchmark/decimal_benchmark.dart
/// dart test -p chrome --compiler dart2wasm benchmark/decimal_benchmark.dart
/// ```
///
/// It prints nanoseconds per operation and asserts nothing about speed; the numbers are for
/// comparison between changes and between platforms, not a gate.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

const int _iterations = 200000;

/// Runs [body] [_iterations] times after a warm-up and returns nanoseconds per call.
double _measure(void Function() body) {
  for (var i = 0; i < _iterations ~/ 4; i++) {
    body();
  }
  final stopwatch = Stopwatch()..start();
  for (var i = 0; i < _iterations; i++) {
    body();
  }
  stopwatch.stop();
  return stopwatch.elapsedMicroseconds * 1000 / _iterations;
}

void main() {
  final money = Decimal128.parse('1234567.89');
  final wide = Decimal128.parse('9.999999999999999999999999999999999E+6144');
  final moneyBytes = (MessagePackWriter()..writeDecimal128(money)).toBytes();
  final wideBytes = (MessagePackWriter()..writeDecimal128(wide)).toBytes();
  final moneyText = Uint8List.fromList('1234567.89'.codeUnits);
  final wideText = Uint8List.fromList(
    '9.999999999999999999999999999999999E+6144'.codeUnits,
  );

  test('decimal128 timings', () {
    final msgPackWriter = MessagePackWriter();
    final jsonWriter = JsonWriter();
    final jsonReader = JsonNumberReader();
    final results = <String, double>{
      'msgpack write decimal128 (money)': _measure(() {
        msgPackWriter
          ..clear()
          ..writeDecimal128(money);
      }),
      'msgpack write decimal128 (34 digits)': _measure(() {
        msgPackWriter
          ..clear()
          ..writeDecimal128(wide);
      }),
      'msgpack read+validate decimal128 (money)': _measure(
        () => MessagePackReader(moneyBytes).readDecimal128(),
      ),
      'msgpack read+validate decimal128 (34 digits)': _measure(
        () => MessagePackReader(wideBytes).readDecimal128(),
      ),
      'json format decimal128 (money)': _measure(() {
        jsonWriter
          ..clear()
          ..writeDecimal128(money);
      }),
      'json format decimal128 (34 digits)': _measure(() {
        jsonWriter
          ..clear()
          ..writeDecimal128(wide);
      }),
      'json parse decimal128 (money)': _measure(
        () => jsonReader.parseDecimal128(moneyText),
      ),
      'json parse decimal128 (34 digits)': _measure(
        () => jsonReader.parseDecimal128(wideText),
      ),
      'json format binary64': _measure(() {
        jsonWriter
          ..clear()
          ..writeBinary64(0.1);
      }),
      'json parse binary64': _measure(
        () => jsonReader.parseBinary64(Uint8List.fromList('0.1'.codeUnits)),
      ),
    };
    final report = StringBuffer(
      'decimal128 timings, ns per operation ($_iterations iterations)\n',
    );
    results.forEach((name, nanoseconds) {
      report.writeln(
        '  ${name.padRight(46)} ${nanoseconds.toStringAsFixed(1).padLeft(10)} ns',
      );
    });
    expect(results.values.every((v) => v > 0), isTrue);
    print(report);
  });
}
