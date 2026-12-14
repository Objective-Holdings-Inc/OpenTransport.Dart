// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generated codecs of `objects.catalog.json` run every case of `objects.json` on both wires, on the Dart VM and
// on dart2wasm, and agree with the catalog-driven interpreter of `open_transport` (the oracle): the same bytes for
// a golden, the same reason for a refusal, on the vectors and on mutations of them.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../../open_transport/test/support/catalog.dart';
import '../../open_transport/test/support/kind_codecs.dart';
import '../../open_transport/test/support/slot_codecs.dart';
import '../../open_transport/test/support/spec_source.dart';
import '../../open_transport/test/support/spec_source_loader.dart';
import '../../open_transport/test/support/vector_file.dart';
import '../../open_transport/test/support/vector_runner.dart';
import 'support/generated_slots.dart';

void main() {
  late VectorFile file;
  late Catalog oracle;
  late FileReport generated;
  late FileReport interpreted;

  KindCodec? generatedCodec(VectorCase c) =>
      generatedCodecOf(TypeExpr.parse(c.slot ?? c.kind), oracle);

  setUpAll(() async {
    final SpecSource source = await openSpecSource();
    oracle = Catalog.parse(await source.read('objects.catalog.json'));
    file = await VectorFile.load(source, 'objects.json');
    unrepresentable.clear();
    generated = runVectorFile(file, catalog: oracle, codecFor: generatedCodec);
    interpreted = runVectorFile(file, catalog: oracle);
    print('generated codecs: ${generated.summary()}');
    print('interpreter:      ${interpreted.summary()}');
    print(
      'typed-unrepresentable write refusals: ${unrepresentable.toSet().toList()..sort()}',
    );
  });

  // 295 cases at spec 5d4fdcb (work package V1: 109 flags cases, three new fixture types); 192 at spec 2d81d3a.
  test('objects.json: all 295 cases pass on both wires through the generated codecs', () {
    expect(generated.failures, isEmpty, reason: generated.failures.join('\n'));
    expect(generated.total, 295);
    expect(generated.passed, 295);
    expect(generated.outOfScope, 0);
    expect(generated.pending, 0);
  });

  test('how the 295 cases reach the generated code: said exactly, not rounded up', () {
    final counts = {for (final p in SlotPath.values) p: 0};
    for (final c in file.cases) {
      counts[slotPath(c.slot)] = counts[slotPath(c.slot)]! + 1;
    }
    print(
      'direct (a generated type is the slot): ${counts[SlotPath.direct]}, '
      'wrapped (a hand-written list, map or nullable of the test support over generated types): ${counts[SlotPath.wrapped]}, '
      'primitive (the runtime codecs only: json trees and nullable<int32>): ${counts[SlotPath.primitive]}',
    );
    expect(counts[SlotPath.direct], 185);
    expect(counts[SlotPath.wrapped], 26);
    expect(counts[SlotPath.primitive], 84);
  });

  test('the interpreter passes the same 295 cases', () {
    expect(interpreted.failures, isEmpty);
    expect(interpreted.passed, 295);
  });

  test('some write refusals are impossible for a generated type, and the interpreter gives their reasons', () {
    // An undeclared enum value cannot be a `Color`, a null cannot be a `Flat5.alpha`, and the only way to build a flags
    // value from an integer, `fromBits`, throws for a bit that no member declares, so no `Permission`, `Access`, `Mask8` or
    // `Mask64` built that way holds one (a cast with `as` may; the codec writer refuses it).
    expect(unrepresentable.toSet().toList()..sort(), [
      'Access: flags-mask',
      'Color: undeclared-enum',
      'Flat5: null-not-allowed',
      'Mask64: flags-mask',
      'Mask8: flags-mask',
      'Permission: flags-mask',
    ]);
  });

  test('the generated codecs and the interpreter agree on every case', () {
    var compared = 0;
    for (final c in file.cases) {
      final g = generatedCodec(c)!;
      final o = slotCodec(c.kind, c.slot, oracle)!;
      if (c.expect == 'refuse') {
        final input = c.wire == 'msgpack'
            ? hexToBytes(c.input!)
            : (c.inputHex != null
                  ? hexToBytes(c.inputHex!)
                  : Uint8List.fromList(utf8.encode(c.input!)));
        final a = c.wire == 'msgpack'
            ? g.fromMsgPack(input)
            : g.fromJson(input);
        final b = c.wire == 'msgpack'
            ? o.fromMsgPack(input)
            : o.fromJson(input);
        expect(a.reason, b.reason, reason: c.id);
        expect(a.value, isNull, reason: c.id);
        compared++;
      } else if (c.expect == 'golden') {
        final a = g.fromMsgPack(hexToBytes(c.msgpack!));
        final b = o.fromMsgPack(hexToBytes(c.msgpack!));
        expect(a.reason, b.reason, reason: c.id);
        expect(
          bytesToHex(g.toJson(a.value!).bytes!),
          bytesToHex(o.toJson(b.value!).bytes!),
          reason: '${c.id}: the same value written as JSON',
        );
        compared++;
      }
    }
    expect(compared, greaterThan(100));
  });

  test('the generated codecs and the interpreter agree on mutations of every golden', () {
    final random = Random(20261201);
    var compared = 0;
    var accepted = 0;
    final goldens = file.cases.where((c) => c.expect == 'golden').toList();
    for (final c in goldens) {
      final g = generatedCodec(c)!;
      final o = slotCodec(c.kind, c.slot, oracle)!;
      for (final wire in ['msgpack', 'json']) {
        final base = wire == 'msgpack'
            ? hexToBytes(c.msgpack!)
            : Uint8List.fromList(utf8.encode(c.json!));
        for (var i = 0; i < 100; i++) {
          final mutated = _mutate(base, random);
          final a = wire == 'msgpack'
              ? g.fromMsgPack(mutated)
              : g.fromJson(mutated);
          final b = wire == 'msgpack'
              ? o.fromMsgPack(mutated)
              : o.fromJson(mutated);
          expect(
            a.reason,
            b.reason,
            reason: '${c.id} $wire ${bytesToHex(mutated)}',
          );
          if (a.value != null) {
            accepted++;
            final again = wire == 'msgpack'
                ? g.toMsgPack(a.value!)
                : g.toJson(a.value!);
            final other = wire == 'msgpack'
                ? o.toMsgPack(b.value!)
                : o.toJson(b.value!);
            expect(again.reason, other.reason, reason: c.id);
            expect(
              again.bytes == null ? null : bytesToHex(again.bytes!),
              other.bytes == null ? null : bytesToHex(other.bytes!),
              reason: c.id,
            );
          }
          compared++;
        }
      }
    }
    print('mutations compared: $compared, accepted by both: $accepted');
    // Every golden, on both wires, 100 mutations each.
    expect(compared, goldens.length * 2 * 100);
  });
}

/// One random edit: flip a byte, drop the last bytes, insert a byte or duplicate the input's tail.
Uint8List _mutate(Uint8List base, Random random) {
  final bytes = base.toList();
  switch (random.nextInt(4)) {
    case 0:
      if (bytes.isNotEmpty) {
        bytes[random.nextInt(bytes.length)] = random.nextInt(256);
      }
    case 1:
      if (bytes.isNotEmpty) {
        bytes.length = random.nextInt(bytes.length);
      }
    case 2:
      bytes.insert(random.nextInt(bytes.length + 1), random.nextInt(256));
    default:
      bytes.addAll(bytes.sublist(bytes.length ~/ 2));
  }
  return Uint8List.fromList(bytes);
}
