---
lockVersion: 6
date: 2026-12-06
owner: the repository owner
built: false
---

# OpenTransport.Dart design lock

Decisions here change only with the owner's say-so. The language-neutral decisions (wire forms, slot
table, hard-coded serialization, IEEE decimals, member order, JSON numbers) are locked in the
`OpenTransport` repository (`DESIGN-LOCK.md` D4 and D9 to D18); this file records only the decisions
that are specific to the Dart implementation and points at those. A change needs `lockVersion + 1`, a
change record with the owner's quoted instruction, and the guard tests kept. `built: false` means no
guard exists yet.

## Locked decisions

### D1. One strict wire form, no serialization configuration

- Decision: the Dart codecs have no option, resolver, converter, naming policy, context, switch or
  annotation that can alter a wire form; readers refuse every other form, and the codecs are our own
  (no third-party decimal or MessagePack package on the wire path).
- Owner words: "every type has exactly one strict wire form, the same in and out, on every wire ... readers refuse every other form" (relayed 2026-11-15, quoted in `OpenTransport` D4) and "We want hard coded always consistent serialization and deserialization. No flexibility in how it's done on client or server. So we need these libraries to force it to our standard." (relayed by the Orchestrator, 2026-11-30, `OpenTransport` D10)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D4, D10
- Guard: `packages/open_transport/test/no_configuration_points_test.dart::PublicSurfaceHasNoOptions`
- Status: LOCKED

### D2. The shared vectors are the proof

- Decision: every wire behaviour is proven by the vectors of the pinned `OpenTransport` spec tag, on the
  Dart VM and on dart2wasm; the vector runner passes every vector that is not marked `pending-owner`, and
  a failure is a bug here or a spec error, never a reason to relax a reader.
- Owner words: "It's perfect or refused." (relayed by the Orchestrator, 2026-12-01, `OpenTransport` D16)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D16
- Guard: `packages/open_transport/test/vector_runner_test.dart::every case passes and none is skipped`
- Status: LOCKED

### D3. IEEE decimals and the full IEEE type set, with a wrapper per kind

- Decision: the decimal slot is IEEE 754 decimal (`Decimal128` general, `Decimal32` and `Decimal64` as
  their own kinds); Dart has no native type for a kind beyond `int`, `double`, `bool` and `Duration`, so
  every other kind is a typed wrapper over the raw IEEE bits with exact conversions; money is never a
  `double`.
- Owner words: "No. Use Decimal128, support all of the DecimalXX for ieee standards. You'll have to convert for RavenDb." and "make sure you have a good solid surface area for all major languages of data types fully supported on IEEE standards." (relayed by the Orchestrator, 2026-11-30, `OpenTransport` D11)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D11, D12, D14
- Guard: `packages/open_transport/test/vector_runner_test.dart::decimal.json: every case passes and none is skipped`
- Status: LOCKED

### D4. Dart targets native and dart2wasm

- Decision: the package targets the Dart VM and dart2wasm; the browser target is dart2wasm only. dart2js is
  UNSUPPORTED for 1.0 (amended by C8): no dart2js build is a supported mode.
  The `ensureExactIntegers` guard of the serialization library is how this package meets OT-WIRE-701: where `int` is
  not exact it refuses with a clear error when a reader or writer is created, so no value is read or written
  inexactly; the two Chrome tests `dart2js_refusal_test.dart` and `generated_dart2js_refusal_test.dart` check it.
- Owner words: "all apps compile to wasm, just debug not. Functionally not an issue, but for correctness production will get you the real deal." (relayed by the Orchestrator, 2026-11-30, `OpenTransport` D15)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D15
- Guard: `packages/open_transport/test/exact_integers_test.dart::passes on the VM and on dart2wasm`
- Status: LOCKED

### D5. No wire profiles

- Decision: there is no wire-profile extension point; the Dart adopters migrate to the package in one cut.
- Owner words: "Q2 drop the profile: YES (single #815 cut)." (relayed by the Orchestrator, 2026-11-30, `OpenTransport` D13)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D13, D18
- Guard: `packages/open_transport/test/no_configuration_points_test.dart::PublicSurfaceHasNoOptions`
- Status: LOCKED

### D6. MessagePack objects are positional arrays, unions are `[case rank, members]`

- Decision: a MessagePack object is an `array` of exactly N items, one per member in the member order of `OpenTransport` OT-WIRE-523
  (position is the rank), with no names and no holes and a null member as `c0`; a reader refuses another length
  (`missing-member`, `unknown-member`) and any token but an array. A union is an `array` of the case tag (the rank of the case id by
  UTF-8 bytes, in the uint family) followed by the members of the case, and a `json` tree is a MessagePack value tree under
  OT-WIRE-540 to 542. JSON stays a name-keyed object in the same order. The Dart primitives are `MessagePackReader.beginObject`,
  `readUnionStart` and `readJsonValue` and `MessagePackWriter.writeUnionStart` and `writeJsonValue`; an object's header is
  `writeArrayHeader` with its member count. A reader never maps another form to a value, and no vector is `pending-owner`.
- Owner words: the owner answered yes to questions O1 to O5 of `messagepack-layout.md`, each as recommended, and approved P15
  (relayed by the Orchestrator, 2026-12-01 07:50 EST; the relay gives the answers, not a sentence to quote, `OpenTransport` D19).
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D17, D19
- Guard: `packages/open_transport/test/vector_runner_test.dart::objects.json: all 192 cases pass on both wires`
- Status: LOCKED

### D7. A uuid is `package:uuid` `UuidValue`, a map may have uuid keys

- Decision: the Dart type of the `uuid` kind is the `UuidValue` of `package:uuid`, in the generated clients and in this package
  itself (`readUuid`, `writeUuid`, and the keys of a map, `readMapUuidKey` and `writeMapUuidKey`); the package's own `WireUuid`
  and the `open_transport_uuid_value` adapter are gone. The reader accepts the ext `0x11` and the canonical lowercase text
  only and refuses every other spelling (`non-canonical-text`, and the ext reasons); the writer writes the canonical lowercase
  text from the 128 bits however the value was built. A map has `string` or `uuid` keys (`OpenTransport` OT-WIRE-513): a
  uuid key is the ext `0x11` on MessagePack and the canonical text on JSON, in strictly ascending order of the 16 bytes.
- Owner words: "It's non-optional. String over the wire but strong types in every client that can represent them." and "it also means that C# gets Guids, of course, not strings, on clients that are generated from the spec file." and "OpenTransport has both Dart and C# client implementations that read the spec JSON file and generate clients from it. Both use UuidValue and Guid respectively automatically as the deserialization types." and "The OpenTransport code should require strong types where the language supports it. Dart and C# do." (relayed by the Orchestrator, 2026-12-01; owner words as relayed; `OpenTransport` D20)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D20, D21 (generated DTOs are immutable: this package's value types stay immutable, and nothing else changes here)
- Guard: `packages/open_transport/test/uuid_key_map_test.dart`; `packages/open_transport/test/bytes_uuid_test.dart`; `packages/open_transport/test/vector_runner_test.dart::wire.json: every case passes and none is skipped`
- Status: LOCKED

### D8. The generator emits strict, immutable, strongly typed code from the catalog and offers no wire option

- Decision: the Dart generator (`packages/open_transport_generator`) reads the catalog of `OpenTransport` `spec/catalog.md` and writes, per
  type, an immutable DTO, enum, flags type or union and the strict codecs of both wires as plain functions over the readers and
  writers of `package:open_transport`. A `uuid` is a `UuidValue` wherever it occurs, a map may have `UuidValue` keys, every DTO has
  `final` fields, `required` constructor parameters, unmodifiable collections and `@MappableClass` with `generateMethods` limited to
  copy, equals and stringify, so no `toMap`, `fromMap` or JSON of `dart_mappable` exists on a DTO. The config has layout and tooling
  keys only: an option that changes a wire form, a naming policy or a converter does not exist, and an unknown key is an error.
  Every generated class and every generated field carries a `dart_mappable` hook that makes the mapper throw on every encode and
  decode (`instantiate`, `Field.encode` and `Field.decode` included), so the mapper of a DTO is no second serialization form and
  no fail-open reader (spike results in `docs/design/open-points.md` S5-Q6); `copyWith`, equality, `hashCode` and `toString` are
  not affected. A closed generic use takes no list, map or bytes as a type argument (`generic-argument-is-collection`), so
  generated code never builds a mutable collection in a type argument; Dart cannot forbid a hand-written `Page<List<String>>`,
  which holds what it is given (S5-Q13).
  The generator never renames a catalog name (a reserved word of Dart is refused, `catalog.md` OT-CAT-093) and never reads a wire
  form from anywhere but the specification.
- Owner words: "All DTOs in all languages that can should be records: on C# IReadOnlyCollection<> (IReadOnlyList/IReadOnlyDictionary as the shape needs) and init-only fields. The same is true for Dart, and in Dart you need to use generators: dart_mappable for copyWith etc., just like swagger_parser. DTOs are always immutable." and "The OpenTransport code should require strong types where the language supports it. Dart and C# do." (relayed by the Orchestrator, 2026-12-01; owner words as relayed, `OpenTransport` D20 and D21)
- Date: 2026-12-01
- Ports: `OpenTransport` DESIGN-LOCK D10, D20, D21; `OpenTransport` `docs/design/generator-requirements.md`
- Guard: `packages/open_transport_generator/test/generated_mapper_refusal_test.dart`; `packages/open_transport_generator/test/generated_frozen_test.dart`; `packages/open_transport_generator/test/generator_test.dart::the guards of generator-requirements.md`; `packages/open_transport_generator/test/cli_test.dart::there is no wire option: an unknown key is an error that names it`; `packages/open_transport_generator/test/generated_objects_vectors_test.dart::objects.json: all 192 cases pass on both wires through the generated codecs`
- Status: LOCKED

## Change records

### C1. Initial lock

- Date: 2026-12-01
- Owner instruction: the quotations under D1 to D5.
- Evidence: none (pre-build)

### C2. MessagePack objects, unions and `json` trees

- Date: 2026-12-01
- Owner instruction: the answers quoted under D6 (`OpenTransport` lock D19: O1 to O5 yes, P15 approved; relayed by the Orchestrator,
  2026-12-01 07:50 EST). Adds D6; D2 is unchanged (no vector is marked `pending-owner` any more).
- Evidence: `objects.json` 188 of 188 passed (spec `85ec7c5`), 0 pending-owner, 0 failed, on the Dart VM and on dart2wasm; the other vector files keep
  their counts.

### C3. `UuidValue` and uuid map keys

- Date: 2026-12-01
- Owner instruction: the four sentences quoted under D7 (`OpenTransport` lock 11, change record C11; relayed by the Orchestrator, 2026-12-01).
- Change: adds D7. `WireUuid` and `packages/open_transport_uuid_value` are removed; the objects count in the D6 guard is 192.
- Evidence: `wire.json` 314 of 314, `objects.json` 192 of 192, the other files unchanged, 0 pending-owner, 0 failed, on the Dart VM and on dart2wasm;
  `generator-diagnostics.json` 30 of 30; the Chrome guard test `dart2js_refusal_test.dart` 2 of 2.

### C4. The generator

- Date: 2026-12-01
- Owner instruction: the sentences quoted under D8 (`OpenTransport` D20 and D21, relayed by the Orchestrator, 2026-12-01).
- Change: adds D8 (slice S5, phase 1: types and codecs; the client surface is S5b). D1 to D7 are unchanged; the config of the generator has no wire option, which D1 requires.
- Evidence: the generated codecs of `objects.catalog.json` pass 192 of 192 cases of `objects.json` on the Dart VM and on dart2wasm; the guard tests of `generator-requirements.md` pass on the generated source of `objects.catalog.json` and `rich.catalog.json`.

### C5. Round 2 of the generator review: the mapper hook and generic arguments

- Date: 2026-12-02
- Owner instruction: round 2 of the review of the generator (relayed by the Orchestrator, 2026-12-02): keep `dart_mappable`, apply a refusing hook to every generated class if a spike shows it works, and a closed generic use takes no list, map or bytes as a type argument.
- Change: D8 text; the decision and the spike are S5-Q6, the rule is `generic-argument-is-collection`.
- Evidence: `test/generated_mapper_refusal_test.dart` (every encode and decode entry point throws on the VM and on dart2wasm, `copyWith`, `==`, `hashCode` and `toString` work), `test/generated_frozen_test.dart`.

### C6. Round 3 of the generator review: the hook on every field, input and formatting limits

- Date: 2026-12-02
- Owner instruction: the final round of the review of the generator (relayed by the Orchestrator, 2026-12-02): the refusing hook on every field, every unreadable input a finding, a bound on formatting time, and the catch-up with the specification at `4a4a000`.
- Change: D8 text (the hook on every field; the sentence on type arguments states what the generator does and what Dart cannot forbid); S5-Q6, S5-Q11 (retired: the catalog's `closedUses`), S5-Q12 items 8 and 9, S5-Q14 (member aliases and the type-text limit).
- Evidence: `test/generated_mapper_refusal_test.dart` (both routes on every class kind), `test/cli_test.dart` (unreadable inputs), `test/generator_limits_test.dart` and `test/generator_slow_test.dart` (the limits).

### C7. Final verification of the generator: alias names and total work

- Date: 2026-12-02
- Owner instruction: the final verification of the generator (relayed by the Orchestrator, 2026-12-02): a member alias must not shadow a name the generated file uses, and the time for a whole catalog is bounded.
- Change: S5-Q14 (the alias rule `Type`, `Type2`, ...; the running output budget; `catalog-too-complex`). D8 is unchanged.
- Evidence: `test/generator_aliases_test.dart`, `test/cli_end_to_end_test.dart` (the failing inputs built and analysed clean), `test/generator_limits_test.dart` and `test/generator_slow_test.dart` (100 classes and 1,800 classes).

### C8. dart2js is unsupported for 1.0

- Date: 2026-12-06
- Owner instruction: owner decision, 2026-12-06 (issue OpenTransport.Dart-archive#80): the browser target is dart2wasm only and dart2js is UNSUPPORTED for 1.0.
- Change: D4 text, as the spec amended D15 (spec commit `abfab39`, D15 and C15; OT-WIRE-701 keeps its MUST and gains a non-normative note that a Dart library's own guard is its way of meeting it). The guard `ensureExactIntegers` is how this package meets OT-WIRE-701; no dart2js build is a supported mode. The earlier wording of D4 (a start-up refusal of 64-bit kinds on a debug dart2js path) is replaced. No code changes; the guard and its two Chrome tests (`dart2js_refusal_test.dart`, `generated_dart2js_refusal_test.dart`) stay.
- Evidence: README.md, `packages/open_transport/README.md`, AGENTS.md rule 4, `docs/design/api-shape.md` and the browser packages say the same.

### C9. Publication bump

- Date: 2026-12-06
- Owner instruction: owner decision, 2026-12-06: `lockVersion` moves once, at publication, with every change accepted since the last bump (lockVersion 5, 2026-12-01).
- Change: `lockVersion` 5 to 6. The text of D1 to D8 is unchanged by this record. The one bump covers these accepted changes: (1) C8, D4 amended on 2026-12-06 (dart2js is unsupported for 1.0, the browser target is dart2wasm only; OpenTransport.Dart-archive#84, d220679); C8 was recorded with `lockVersion` still 5, and this bump carries it. (2) `OpenTransport` D21 amended on 2026-12-02 (spec C13, OT-CAT-110, OT-CAT-111): a catalog `clientDefault` on a request-only member is a named constructor default of the generated client, the writer still writes the member and the reader still refuses a missing one (OpenTransport.Dart-archive#23, b6136ef); D8 ports D21 and is unchanged. (3) The anonymous-operation marker, merged by OpenTransport.Dart-archive#91 before publication and so carried by this one bump (`lockVersion` stays 6): owner decision, 2026-12-06, `OpenTransport` issue OpenTransport-archive#80, option (a): the catalog gets `security.anonymous` on an operation, which lets an anonymous session (OT-SES-226) call it (spec C14, spec commit `abfab39`, OT-CAT-120, OT-CAT-121). The generator reads the one form `security: { "anonymous": true }` on an operation, refuses every other form as `schema`, and reports `anonymous-on-push`, `anonymous-on-record` and `anonymous-with-roles` at the pointer of the marker. `OperationDecl.anonymous` carries the marker; a generated method gains only a doc comment line: no signature changes, the client refuses no call itself, and no option exists (D8). A hub or service `security` without `roles` is now one `schema` finding at `/security`. `SessionClient` is unchanged apart from its corrected doc comment: a null token provider is the only way to open an anonymous session. D8 ports the marker and is unchanged. Not included: the `package:decimal` conversion (issues 33 and 77, the owner answer "The lock wins: Decimal128") confirms D3 and changes none of it; the other commits since lockVersion 5 (the session layer, the native and browser transports, generator fixes, the package gate, OpenTransport.Dart-archive#87) build decisions that are already locked or rules already in the spec.
- Evidence: none to run for the bump: no test pins `lockVersion`, and the guards of D1 to D8 are unchanged. Each cited commit carries its own tests; for the marker (3): `catalog_reader_test.dart` (the 18 `anonymous-*` cases of `refusals.json` compared exactly, `anonymous.catalog.json` accepted), `generator_anonymous_test.dart`, `generated_anonymous_client_test.dart`, `conformance_test.dart` (every anonymous scenario classified) and PR OpenTransport.Dart-archive#91.
