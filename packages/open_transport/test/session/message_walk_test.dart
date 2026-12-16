// The walk of OT-SES-354 and the charge of OT-SES-353: the 33 payloads of `conformance/session/message-values.json` with the number
// of values the walk counts in each, and the properties the rule states (no recursion, no state per level, an early stop).
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport/src/session/message_walk.dart';
import 'package:test/test.dart';

import '../support/spec_source_loader.dart';

/// The most values a test lets the walk count: no stop.
const int _noStop = 1 << 40;

void main() {
  late List<Map<String, Object?>> cases;

  setUpAll(() async {
    final source = await openSpecSource();
    final text = await source.read('message-values.json');
    cases = [
      for (final raw
          in (jsonDecode(text) as Map<String, Object?>)['cases']!
              as List<Object?>)
        raw! as Map<String, Object?>,
    ];
  });

  Uint8List payloadOf(Map<String, Object?> c) => c.containsKey('hex')
      ? Uint8List.fromList([
          for (var i = 0; i < (c['hex']! as String).length; i += 2)
            int.parse((c['hex']! as String).substring(i, i + 2), radix: 16),
        ])
      : Uint8List.fromList(utf8.encode(c['text']! as String));

  SessionCodecKind codecOf(Map<String, Object?> c) => c['codec'] == 'msgpack'
      ? SessionCodecKind.messagePack
      : SessionCodecKind.json;

  test('message-values.json holds the 33 payloads that the walk counts: every count is the one of the spec', () {
    expect(cases, hasLength(33));
    final failures = <String>[];
    for (final c in cases) {
      final counted = MessageWalk.count(codecOf(c), payloadOf(c), _noStop);
      if (counted != c['values']) {
        failures.add(
          '${c['id']}: counted $counted, the spec says ${c['values']}',
        );
      }
    }
    expect(failures, isEmpty);
  });

  test('the walk may stop once it has counted what matters: the count of a walk that stops is the stop, never more', () {
    for (final c in cases) {
      final values = c['values']! as int;
      if (values == 0) {
        continue;
      }
      expect(
        MessageWalk.count(codecOf(c), payloadOf(c), values - 1),
        values - 1,
        reason: '${c['id']}: stops at ${values - 1}',
      );
      expect(
        MessageWalk.count(codecOf(c), payloadOf(c), values),
        values,
        reason: '${c['id']}: stops at $values, which it counts',
      );
    }
  });

  test('the charge is the payload plus 64 bytes for each value when it fits the budget, and above the budget when it does not', () {
    for (final c in cases) {
      final payload = payloadOf(c);
      final values = c['values']! as int;
      final exact = payload.length + 64 * values;
      expect(
        MessageWalk.charge(codecOf(c), payload, exact),
        exact,
        reason: '${c['id']}: fits the budget to the byte',
      );
      if (exact > 0) {
        expect(
          MessageWalk.charge(codecOf(c), payload, exact - 1),
          greaterThan(exact - 1),
          reason: '${c['id']}: one byte below the budget does not fit',
        );
      }
    }
  });

  test('a payload that is longer than the budget does not fit, whatever it holds, and an empty payload is charged nothing', () {
    expect(
      MessageWalk.charge(
        SessionCodecKind.messagePack,
        Uint8List.fromList([1, 2, 3]),
        2,
      ),
      greaterThan(2),
    );
    expect(
      MessageWalk.charge(SessionCodecKind.messagePack, Uint8List(0), 0),
      0,
    );
    expect(MessageWalk.charge(SessionCodecKind.json, Uint8List(0), 0), 0);
  });

  test('4 MiB of nested arrays are walked with no recursion and no state per level, on MessagePack and on JSON', () {
    const size = 4 * 1024 * 1024;
    final nested = Uint8List(size)..fillRange(0, size, 0x91);
    expect(
      MessageWalk.count(SessionCodecKind.messagePack, nested, _noStop),
      size,
      reason: 'each 91 opens an array of one item: one value each',
    );
    final brackets = Uint8List(size)..fillRange(0, size, 0x5b);
    expect(
      MessageWalk.count(SessionCodecKind.json, brackets, _noStop),
      size,
      reason: 'each [ opens one value, and the depth is one integer',
    );
  });

  test('message-of-millions-of-values-closes-overloaded: an array of 4,194,299 items of exactly 4 MiB counts 4,194,300 values, far over the 16 MiB budget', () {
    // `dd 003ffffb`: an array of 4,194,299 items, each the one byte `01`.
    final payload = Uint8List(4 * 1024 * 1024)
      ..setRange(0, 5, const [0xdd, 0x00, 0x3f, 0xff, 0xfb])
      ..fillRange(5, 4 * 1024 * 1024, 0x01);
    expect(
      MessageWalk.count(SessionCodecKind.messagePack, payload, _noStop),
      4194300,
    );
    expect(
      MessageWalk.charge(
        SessionCodecKind.messagePack,
        payload,
        SessionLimits.sessionBufferedBytes,
      ),
      greaterThan(SessionLimits.sessionBufferedBytes),
    );
  });
}
