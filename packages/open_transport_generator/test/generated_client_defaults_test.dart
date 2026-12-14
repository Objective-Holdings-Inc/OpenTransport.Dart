// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The generated DTOs of `client-defaults.catalog.json`: a `clientDefault` is a constructor constant (OT-CAT-110),
// not a wire default. Omitting the argument writes the same bytes as passing the constant; a frame that omits the
// member is still refused (OT-WIRE-551, 552).
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'fixtures/out/client_defaults/client_defaults.dart';

const String nasty = 'say "hi" \\ \$ {x} café';

Draft filled({
  required bool active,
  required String blank,
  required int? count,
  required Color hue,
  required String label,
  required int level,
  required String literal,
  required String? note,
  required Int128 wide,
}) => Draft(
  active: active,
  blank: blank,
  count: count,
  hue: hue,
  label: label,
  level: level,
  literal: literal,
  note: note,
  wide: wide,
);

Draft explicit() => filled(
  active: false,
  blank: '',
  count: 4,
  hue: Color.blue,
  label: 'none',
  level: 7,
  literal: nasty,
  note: null,
  wide: const Int128.fromParts(0, 0),
);

void main() {
  test('omitting every argument yields the catalog constants', () {
    const omitted = Draft();
    expect(omitted.active, isFalse);
    expect(omitted.blank, '');
    expect(omitted.count, 4);
    expect(omitted.hue, Color.blue);
    expect(omitted.label, 'none');
    expect(omitted.level, 7);
    expect(omitted.literal, nasty);
    expect(omitted.note, isNull);
    expect(omitted.wide, const Int128.fromParts(0, 0));
    expect(omitted, explicit());
    expect(omitted.hashCode, explicit().hashCode);
    expect(omitted.toString(), contains('Draft('));
  });

  test('the bytes written for an omitted argument equal the bytes for the explicit default', () {
    const omitted = Draft();
    final wanted = explicit();
    final jsonOmitted = JsonWriter();
    final jsonWanted = JsonWriter();
    expect(DraftCodec.writeJson(jsonOmitted, omitted), WireReason.none);
    expect(DraftCodec.writeJson(jsonWanted, wanted), WireReason.none);
    expect(jsonOmitted.toBytes(), jsonWanted.toBytes());
    final packOmitted = MessagePackWriter();
    final packWanted = MessagePackWriter();
    expect(DraftCodec.writeMessagePack(packOmitted, omitted), WireReason.none);
    expect(DraftCodec.writeMessagePack(packWanted, wanted), WireReason.none);
    expect(packOmitted.toBytes(), packWanted.toBytes());
  });

  test('a frame that omits a member is refused; the reader does not use the default', () {
    final empty = JsonReader(Uint8List.fromList('{}'.codeUnits));
    expect(DraftCodec.readJson(empty), isNull);
    expect(empty.reason, WireReason.missingMember);
    final missingWide = JsonReader(
      Uint8List.fromList(
        '{"active":false,"blank":"","count":4,"hue":1,"label":"none","level":7,"literal":"x","note":null}'
            .codeUnits,
      ),
    );
    expect(DraftCodec.readJson(missingWide), isNull);
    expect(missingWide.reason, WireReason.missingMember);
    final short = MessagePackReader(Uint8List.fromList([0x90]));
    expect(DraftCodec.readMessagePack(short), isNull);
    expect(short.reason, WireReason.missingMember);
  });

  test('a round trip of the omitted Draft reads the constants back', () {
    const omitted = Draft();
    final json = JsonWriter();
    expect(DraftCodec.writeJson(json, omitted), WireReason.none);
    final fromJson = DraftCodec.readJson(JsonReader(json.toBytes()));
    expect(fromJson, omitted);
    expect(fromJson!.literal, nasty);
    final pack = MessagePackWriter();
    expect(DraftCodec.writeMessagePack(pack, omitted), WireReason.none);
    expect(
      DraftCodec.readMessagePack(MessagePackReader(pack.toBytes())),
      omitted,
    );
  });

  test('copyWith, Filter default, and a member without clientDefault stay as they are', () {
    const omitted = Draft();
    expect(omitted.copyWith(level: 9).level, 9);
    expect(omitted.copyWith(level: 9).literal, nasty);
    expect(const Filter().include, isTrue);
    expect(const Filter(include: false).include, isFalse);
    expect(const SurveyPatch().note, 'keep');
    const query = Query(filter: Filter());
    expect(query.filter.include, isTrue);
  });

  test('the mapper still refuses every encode and decode', () {
    const omitted = Draft();
    expect(
      () => DraftMapper.ensureInitialized().encodeJson(omitted),
      throwsA(anything),
    );
    expect(
      () => DraftMapper.ensureInitialized().decodeMap<Draft>({}),
      throwsA(anything),
    );
  });
}
