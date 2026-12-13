// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// A union whose cases derive from it through an abstract type: the union, the abstract type and the cases are one
// library, a `switch` over the union is exhaustive, a case is also a type of its own, and members of the abstract level
// come before those of the case on both wires.
@TestOn('vm || wasm')
library;

import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

import 'fixtures/out/family/family.dart';

void main() {
  final cat = Cat(name: 'Tom', owner: null, tags: {}, lives: 9);
  final dog = Dog(
    name: 'Rex',
    owner: 'Ann',
    tags: {'b': null, 'a': 'x'},
    barks: [1, 2],
  );

  test('a case written through the union carries the members of every level in position order', () {
    final json = JsonWriter();
    expect(AnimalCodec.writeJson(json, dog), WireReason.none);
    expect(
      json.toText(),
      '{"\$type":"dog","name":"Rex","owner":"Ann","tags":{"a":"x","b":null},"barks":[1,2]}',
    );
    final pack = MessagePackWriter();
    expect(AnimalCodec.writeMessagePack(pack, cat), WireReason.none);
    // [tag 0, "Tom", nil, {}, 9]: an array of 5, the tag, then the four members of the chain.
    expect(
      pack.toBytes(),
      Uint8List.fromList([
        0x95,
        0x00,
        0xa3,
        0x54,
        0x6f,
        0x6d,
        0xc0,
        0x80,
        0x09,
      ]),
    );
  });

  test('both wires round-trip every case, as a union value, in a list and as a nullable', () {
    final zoo = Zoo(all: [cat, dog], maybe: dog, star: dog);
    final json = JsonWriter();
    expect(ZooCodec.writeJson(json, zoo), WireReason.none);
    final fromJson = ZooCodec.readJson(JsonReader(json.toBytes()));
    expect(fromJson, zoo);
    final pack = MessagePackWriter();
    expect(ZooCodec.writeMessagePack(pack, zoo), WireReason.none);
    expect(ZooCodec.readMessagePack(MessagePackReader(pack.toBytes())), zoo);
    final empty = Zoo(all: [], maybe: null, star: dog);
    final again = JsonWriter();
    expect(ZooCodec.writeJson(again, empty), WireReason.none);
    expect(ZooCodec.readJson(JsonReader(again.toBytes())), empty);
  });

  test('a case is a type of its own: its codec writes an object without the case head', () {
    final json = JsonWriter();
    expect(DogCodec.writeJson(json, dog), WireReason.none);
    expect(
      json.toText(),
      '{"name":"Rex","owner":"Ann","tags":{"a":"x","b":null},"barks":[1,2]}',
    );
    expect(DogCodec.readJson(JsonReader(json.toBytes())), dog);
    final pack = MessagePackWriter();
    expect(DogCodec.writeMessagePack(pack, dog), WireReason.none);
    expect(DogCodec.readMessagePack(MessagePackReader(pack.toBytes())), dog);
  });

  test(
    'a switch over the union covers its cases, and copyWith keeps the case',
    () {
      final Animal animal = dog;
      expect(switch (animal) {
        Cat() => 'cat',
        Dog() => 'dog',
      }, 'dog');
      final renamed = animal.copyWith(name: 'Max');
      expect(
        renamed,
        isA<Dog>().having((d) => d.name, 'name', 'Max').having(
          (d) => d.barks,
          'barks',
          [1, 2],
        ),
      );
      expect(() => dog.barks.add(3), throwsUnsupportedError);
      expect(() => dog.tags['c'] = 'y', throwsUnsupportedError);
    },
  );

  test('a case that arrives with the wrong member count is refused', () {
    final short = MessagePackReader(
      Uint8List.fromList([0x94, 0x00, 0xa1, 0x61, 0xc0, 0x80]),
    );
    expect(AnimalCodec.readMessagePack(short), isNull);
    expect(short.reason, WireReason.missingMember);
  });
}
