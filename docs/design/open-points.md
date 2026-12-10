# Open points of slices S4a, S4b, S4c, ST1 and S5

The first part is S4a (the numeric core); S4b (strings, bytes, uuid, dates and times, lists, maps, nullables) follows it
and resolves two of its questions; S4c (objects, unions and `json` values, JSON first and then MessagePack) is the last
section.

Each point is a place where `OpenTransport` (the spec text, `slots.json`, the vectors or the data-type design) does
not decide, disagrees with itself, or where this implementation had to choose. The spec repository was not edited.
Every choice below is built in and covered by a test unless it says otherwise.

## Findings in the spec repository

### S4a-1. `vectors/README.md` case counts are stale

`vectors/README.md` (table "Files") says `ieee.json` has 265 cases and `wire.json` 138. The files hold 486 and 152
(`manifest.json` plans 486 and 152; the runner checks every file against the manifest). `manifest.json` has
`numericTarget` 960, and the four numeric files hold 947 cases (486 + 180 + 167 + 114).

### S4a-2. Vectors that name a .NET-only type

`decimal-arith.json` has 12 `convert` cases whose target or source is `fixed96`, the shape of `System.Decimal`
(a 96-bit coefficient with a scale of 0 to 28). Dart has no such type. S4a applied the rule of the vector format to the
datum in the runner itself, so those cases tested the runner's predicate, not a library type.

**Resolved in S4b (owner thread):** a language without a `fixed96` type marks these cases out-of-scope. The runner no
longer applies the predicate; it counts the 12 cases as out-of-scope with the reason `fixed96 has no Dart type` in the
per-file report, on the VM and on dart2wasm alike, and never skips one silently. `decimal-arith.json` therefore reports
102 passed and 12 out-of-scope of 114.

### S4a-3. `checkedAgainst` has no `dart-native` or `dart-wasm` yet

`vectors/README.md` allows the entries `dart-native` and `dart-wasm`; the files do not list them. The Dart runner now
passes every case of the four numeric files on both. The spec repository can add the entries.

### S4a-4. Slot-table notes versus the data-type matrix

`slots.json` says `Uint64` is an "extension type over int bits" and `Float32` a "wrapper over double with the fround
invariant"; `data-type-matrix.md` section 4 says `fromBits` validates and `==` of a decimal is by value (as C#).
Three of those are not followed, with reasons; the fourth (decimal `==`) is followed since S4b:

- **Value classes, not extension types.** An extension type cannot override `toString`, so `'$value'` would print the
  raw `int` of the bits, and `x is Decimal32` is true for every `int` at run time, which breaks any dispatch on type
  in the later object layers. `Uint64`, `Float16`, `Float32`, `Decimal32` and `Decimal64` are `final class` values
  with one `int` field. The cost is one small allocation per value read; `Decimal128`, `Float128`, `Int128` and
  `Uint128` hold two `int`s and allocate the same way.
- **`Float32` over its 32 bits, not over a `double`.** Equality by bits (negative zero is not positive zero) and a NaN
  that keeps its payload (a writer refuses it by name) need the bits. `toDouble()` is exact and
  `fromDoubleRounded` / `fromDoubleExact` are the named conversions in.
- **`fromBits` does not validate.** The `write-refuse` vectors hand the writer a decimal or float whose bits are NaN
  (`{"bits": "7c000000"}`); the wrapper must hold them for the writer to refuse them. Validation is at the wire
  (reader and writer) and in `fromDatum`.
- **`==` of a decimal is by value, as in C# (resolved in S4b, owner thread).** `Decimal32`, `Decimal64` and
  `Decimal128` compare, hash and order by value: `1.50 == 1.5`, a negative zero equals zero, and `hashCode` agrees with
  `==`. A pattern that holds no datum (NaN, an infinity, a coefficient of 10^p or more) equals only the very same bits and
  `compareTo` throws for it. `sameDatum(other)` is the identity of the bits that a round trip keeps (`1.50` is not the
  same datum as `1.5`); the vector runner compares read-back values with it, so a reader that dropped the exponent still
  fails. `Decimal32` and `Decimal64` gained `compareTo`.

## Choices the spec leaves open (the same choices as the .NET implementation)

The numbering follows `OpenTransport.NET` `docs/design/open-points.md` (S1a-n) where the point is the same.

- **S1a-1, a syntax error is judged before the length bound** in a JSON number (`+11111` in an int8 slot is
  `syntax`, not `too-long`). No vector has both faults.
- **S1a-2, bytes after a JSON value are `syntax`**, never `trailing-bytes`; `JsonNumberReader` takes the exact bytes of
  one value and never trims whitespace (design lock D16).
- **S1a-3, empty input is `under-read`** on both wires.
- **S1a-4, an ext token in a slot that is not an ext slot is `wrong-type`**; in an ext slot, `fixext 1` and `ext 8`,
  `16`, `32` are `ext-mismatch`; `c1` is `syntax`; nil is `null-not-allowed` everywhere.
- **S1a-5, the code wins over the width**: the decimal128 code in a `fixext 8` is `ext-mismatch`, not `length`; the header
  is judged before the payload.
- **S1a-6, non-shortest is judged before range** (`d3 ff..ff` in a uint64 slot is `non-shortest`).
- **S1a-7, decimal arithmetic** clamps as IEEE does (zeros are added only to bring a too large exponent into range,
  digits are dropped only when they are zeros), a zero result is positive zero, `non-finite` wins over `range` when a
  result is above the largest value and too wide, and `round` accepts a negative digit count. No vector decides these;
  the property tests in `test/decimal_test.dart` pin them.
- **S1a-9, bits that are no datum are `range` on write**; NaN and the infinities are `non-finite`.
- **S1a-10, the float grammar is a filter and the equality with the writer's text decides.**

## Choices of this implementation

- **S4a-5, refusals are returned on the wire path and thrown by the helpers** (`api-shape.md`).
- **S4a-6, `ensureExactIntegers()` is called by every constructor of a reader, a writer and a 128-bit type**, because a
  library has no start-up hook. An application can call it from `main` to fail before any work. Checked by compiling
  with dart2js and running in Chrome (`test/dart2js_refusal_test.dart`, `generated_dart2js_refusal_test.dart`). dart2js
  itself is unsupported for 1.0 (owner decision, 2026-12-06, issue OpenTransport.Dart-archive#80); the guard is how this package meets OT-WIRE-701.
- **S4a-7, one algorithm for every float width.** Text and rounding use exact big integers for binary16, 32, 64 and
  128 alike; the runtime's `double.parse` and `double.toString` are not on the wire path. The tests use
  `double.toString` as an independent oracle for binary64 digits only. A BigInt formatter is slow (about 1.3 us for a
  binary64 text); a platform fast path for binary64 can come later, with this code as the reference.
- **S4a-8, the JSON decimal and float readers allocate** (a `String` of the digits and of the canonical text). The
  decimal128 JSON parse of a money value takes about 0.4 us on the VM; the MessagePack paths allocate only the value.
- **S4a-9, the vector runner reads the spec from `OPENTRANSPORT_SPEC`, else the sibling `OpenTransport` folder searched
  upward**, so a worktree under `.worktrees` finds it; a missing spec fails naming every path tried. On dart2wasm a
  tool copies the spec files into the git-ignored `test/generated/spec` and the test fetches them from the test
  server.

## Gaps found while testing

- The shortest-form boundary vectors the .NET slice asked for (`cc 7f`, `cd 00 ff`, ...) are now in `ieee.json`; the
  Dart `integer_codec_test.dart` checks every format boundary for every width as well.
- `objects.json` held `pending-owner` cases for the MessagePack object and union layout (open point P15, approved as design
  lock D19 and built in the second part of S4c). S4a counted all of `objects.json` and `wire.json` as pending-owner or
  out-of-scope; S4b runs every case of `wire.json`.

## Slice S4b: strings, bytes, uuid, dates and times, lists, maps and nullables

The spec repository was not edited. The numbers below are for `wire.json` at spec commit `3075f94` (218 cases, all run
and passed on the VM and on dart2wasm); `ieee.json` 488, `json-numbers.json` 170, `decimal.json` 180 and
`decimal-arith.json` 114 (12 out-of-scope, S4a-2) also pass.

### S4b findings in the spec repository

- **S4b-F1, `slots.json` names `UuidValue` as the Dart uuid type.** (Superseded by ST1 below: the wire type is `UuidValue`.)
  The owner ruling is an own codec with no
  `package:uuid` on the wire path, so the wire type is `WireUuid` (a value over the 16 bytes) and the Dart column should
  say so. `UuidValue` stays the application type: the optional package `open_transport_uuid_value` converts both ways
  (see S4b-8). The `datetime` note ("UTC DateTime + offset minutes") should read "UTC epoch microseconds + offset
  minutes": the type holds no `DateTime`.
- **S4b-F2, P19 (design lock D18, `DateOnly` and `TimeOnly` as integers).** This implementation follows the spec text and
  the vectors: `date` and `time` are text on both wires and a reader refuses an integer (`wrong-type`). Nothing in S4b
  depends on how the owner words D18.
- **S4b-F3, P20 (which fault wins across tokens).** The readers judge in text order, option (a): the first fault in the
  bytes decides, so `{"a":"x","b":tru` is `wrong-type` and a string `"\ud800\x"` is `non-canonical-text`. The readers
  allocate nothing to look ahead.
- **S4b-F4, P22 (writers and the depth limit).** The writers refuse the 65th level (`depth`) and write nothing, as the
  .NET writers do (option a). No `write-refuse` vector exists; `container_test.dart` asserts it.
- **S4b-F5, vectors missing.** `datetime.refuse.instant-before-year-1` has no twin for the other end: a text whose local
  reading is in year 9999 and whose UTC instant is in year 10000 (`9999-12-31T23:00:00.000000-01:00`) is `range`, and the
  tests assert it; a vector would pin it for the other languages. The same holds for a local reading before year 1 with a
  UTC instant in year 1, which is not a text at all (the year has 4 digits and is not `0000`), so the writer side
  (`OffsetDateTime.fromEpochMicroseconds(minUtc, -60)`) is the only place it can be tested.
- **S4b-F6, `objects.json`.** Its 5 scalar nullable cases run with the codecs of this slice and pass; the 45 `json`-kind
  cases (OT-WIRE-540) and the object, enum, flags, generic and union cases are counted out-of-scope (a later slice) or
  pending-owner (P15, built in S4c). `vectors/README.md` and the manifest agree with the files.

### S4b choices of this implementation

- **S4b-1, names.** The value types are `LocalDate`, `LocalTime`, `OffsetDateTime` (the `slots.json` names) and
  `WireUuid`. `Uuid` is not used: `package:uuid` exports a generator class `Uuid` that application code imports, and a
  clash would force a prefix on every import.
- **S4b-2, a finer value is refused where it enters.** The date and time value types hold whole microseconds, so a
  writer cannot be handed a sub-microsecond part. `LocalTime.fromNanosecondOfDay`, `OffsetDateTime.fromEpochNanoseconds`
  and `WireDuration.fromNanoseconds` take a `BigInt` count of nanoseconds and throw `sub-microsecond`; nothing rounds or
  truncates. The `write-refuse` vectors of `time`, `datetime` and `duration` assert the reason of that conversion
  (`_writeRefuse` of the runner). A `DateTime` cannot carry a finer part either.
- **S4b-3, `OffsetDateTime` `==` is by instant (open question).** As `DateTimeOffset` in C#, and as the owner ruled for the
  decimals: `==`, `hashCode` and `compareTo` use the UTC instant, so the same instant in two offsets is equal;
  `sameDatum` also compares the offset, which a round trip must keep, and the runner compares read-back values with it.
  The alternative is `==` by instant and offset, which changes one line and the doc comment.
- **S4b-4, one JSON writer, a reader over the number reader.** `JsonNumberWriter` became `JsonWriter`: one buffer that
  writes every kind and places the commas and colons itself. `JsonReader` is new: it cuts a number out as the exact bytes
  of its token and hands them to the `JsonNumberReader`, which stays public as the judge of one number token (so the 947
  numeric vectors now run through `JsonReader`). Reading and writing a number are the same calls on both wires
  (`readInt32`, `writeInt32`).
- **S4b-5, container API.** MessagePack knows the count first (`readArrayHeader` returns it, `endContainer` closes),
  JSON finds the end (`readArrayStart` returns whether there are items, `readArrayNext` after each item). The reader and
  the writer keep the previous map key of every open level themselves, so a caller cannot skip the order check:
  `readMapKey` and `writeMapKey` refuse `duplicate-key` and `unsorted-key`. Misuse (`endContainer` with nothing open, a
  map key outside a map) throws a `StateError`: it is a caller bug, not an input, so the "wire path never throws"
  promise of the API shape holds for every byte sequence.
- **S4b-6, a writer refuses unsorted keys, it does not sort.** OT-WIRE-511 asks for a sorted wire; `MapKeyOrder.compare`
  is the one comparison (UTF-8 byte order, not UTF-16 order) for the caller that holds a `Map`, and the writer refuses
  what is out of order.
- **S4b-7, strings and bytes are copies.** `readString` decodes (after one validating pass) and `readBytes` copies, so a
  value never aliases the input buffer.
- **S4b-8, the uuid seam is a separate package.** (Superseded by ST1: the package is removed.)
  `packages/open_transport_uuid_value` depends on `open_transport` and
  `package:uuid` and holds two extension methods, `WireUuid.toUuidValue()` and `UuidValue.toWireUuid()`. Both go through
  the canonical lowercase text, so a `UuidValue` built with `UuidValue.raw` from another spelling is refused, not
  normalised. `open_transport` has no dependency on a uuid package.
- **S4b-9, `DateTime` only in `dart_date_time_adapter.dart`.** `DateTime.toWireDateTime()` (a UTC value gets offset 0, a
  local value keeps its time zone's offset at that instant, `range` when that is not whole minutes within 14 hours),
  `DateTime.toWireDate()`, `OffsetDateTime.toDartDateTimeUtc()` and `LocalDate.toDartDateTimeUtc()`. The calendar is
  integer arithmetic (`civil_calendar.dart`) and `time_types_test.dart` checks every day of years 1 to 9999 and every
  offset against `DateTime` as an oracle.
- **S4b-10, enums.** `WireEnums.checkEnum` and `checkFlags` take the declared values as a `List<int>`; a `uint64`
  underlying kind passes `Uint64.bits`, and both checks work on the 64-bit pattern.
- **S4b-11, a JSON key that is no string is `syntax`; a MessagePack one is `wrong-type`** (OT-WIRE-512, now text), and a
  repeated non-adjacent key is `unsorted-key` because each key is judged against its predecessor only.
- **S4b-12, `duration` was complete in S4a.** A Dart `Duration` holds any int64 count of microseconds on the VM and on
  dart2wasm, so the range question of P21 does not arise; `container_test.dart` pins the minimum and the maximum on both
  wires.
- **S4b-13, the unit of the reader is the token.** Every string is scanned in text order, so the first fault decides
  (`syntax` for a raw control character or a malformed escape, `non-canonical-text` for a well-formed escape the writer
  never writes, `invalid-utf8`, `under-read` for a text that ends first, a truncated UTF-8 sequence at the end of the
  input included); a string that holds the text of a kind (bytes, uuid, dates and times) refuses any escape before the
  kind's grammar (OT-WIRE-028).

## Slice S4c: objects, unions and `json` values on JSON and MessagePack

The spec repository was not edited. The JSON half was built against spec commit `fe43dc9` (P25 to P27 checked against
`0ba2b1b`); the MessagePack half (design lock D19: objects are positional arrays, unions are `[case rank, members]`, a `json`
tree is a MessagePack value tree) against `5d9716f`, where no vector is `pending-owner` any more.

### S4c results for `objects.json` (188 cases)

- 188 passed, 0 pending-owner, 0 out-of-scope, 0 failed, on the VM and on dart2wasm alike (spec `85ec7c5`; at `5d9716f` it was 179 cases, and before the MessagePack half: 117
  passed and 62 pending-owner, of which 47 were marked in the file and 15 were the MessagePack `json.refuse.*` cases that the
  file did not mark).
- Per kind: enum 7, flags 6, generic 7, json 79, nullable 8, ref 55, union 26 (all passed, both wires).
- The other files keep their counts: `ieee.json` 488, `decimal.json` 180, `json-numbers.json` 170, `wire.json` 269 and
  `generator-diagnostics.json` 21 passed, `decimal-arith.json` 102 passed and 12 out-of-scope (`fixed96`, S4a-2).
- The runner keeps one pending-owner rule only: a case the file marks `status: pending-owner` is reported with its id and never
  run, because the vector format allows the mark. No case carries it, and `vector_runner_test.dart` asserts `pending == 0` for
  every file. The MessagePack-held bucket and the "passed on the JSON side only" line are gone.

### S4c findings in the spec repository

- **S4c-F1, `slots.json` says the Dart `json` type is `Object?`.** The owner-thread brief asked for an own immutable tree
  (`JsonValue`: `JsonNull`, `JsonBoolean`, `JsonInteger`, `JsonNumber`, `JsonString`, `JsonArray`, `JsonObject`), which is
  what is built; the column should name it. An `Object?` tree cannot tell the integer 1 from the number 1.0 at a type
  level and has no key order, which the wire fixes.
- **S4c-F2, `slots.json` `valueSet` for `json` says "finite binary64 non-integral values", OT-WIRE-541 says "an integer within
  int64".** The two differ for a whole number of 2^63 or more (every double from 2^53 up is whole). This implementation
  follows OT-WIRE-541 and the vectors. Resolved by OT-WIRE-542 (S4c-3): the writer refuses a whole number of 2^63 or more.
- **S4c-F3, vectors that were missing** (each is built in and has a test here; a vector would pin it for the other
  languages). Spec commit `0ba2b1b` added the `$type` that is not a string (S4c-4), the member-name escapes and the trailing
  comma; the rest of the list is as it was: a union whose first key is escaped (`escaped-name`); a canonical
  escape (`\n`) and a solidus escape (`\/`) in a member name, where only `\u0061` is covered; an empty object where a
  non-empty one is needed (`{}` for `Flat5` is `missing-member`) and an object of a type with no members that is not
  empty; a trailing comma and a missing comma inside an object; an enum or flags member inside an object; a member name
  that is a prefix of, or extends, the expected one; a `list<Shape>` item with a case member out of order.
- **S4c-F4, `generator-diagnostics.json` does not say which diagnostic wins when a type has two faults.** Each case has
  one. The test code checks in this order: `invalid-member-name`, `invalid-case-id`, `negative-order`,
  `duplicate-order`, `duplicate-member-name`, `invalid-position`.
- **S4c-F5, the fixture holds no generic type with two parameters, no generic parent and no recursive type.** The test
  interpreter supports parameters by name, binds the members of a type on first use (so a recursive type works) and
  refuses a generic parent; none of it is exercised by a vector.
- **S4c-F6, a whole binary64 of 2^63 or more: OT-WIRE-001 needed a reader rule that the spec did not state (resolved in the
  spec, OT-WIRE-542, point P25 reader flip, spec `85ec7c5`).** OT-WIRE-541 refused a float that holds an integer within int64
  and OT-WIRE-542 only the writer's whole numbers of 2^63 or more, while OT-WIRE-001 says `write(read(bytes)) == bytes`; a
  reader that took `cb 43e0000000000000` or the JSON token `1e+21` broke it. The MessagePack fuzz test found it. The spec now
  binds readers to the writer's rule and judging order (`non-finite`, `integral-double`, `range`) and has nine vectors
  (`json.refuse.whole-*`: `range`, except `cbc3e0000000000000`, -2^63, which is `integral-double`); all nine pass on the VM and
  on dart2wasm with no change to the readers. `OpenTransport.NET` (S1c-1) has to follow.
- **S4c-F7, vectors missing for the MessagePack layout** (each is built in and has a test here; spec point P28 records them as unpinned defaults). A union tag that is not shortest
  (`92cc0001`), negative (`92ff01`), 2^63 or more, cut (`91cc`), or a token that is nil, a boolean or an array (`92c001`); `c1` as
  a tag; `depth` against the member count (64 lists, then a two-item array for `Flat5`: depth comes first, S4c-16); a `json` float
  32 (`ca`) and a fixext or ext 8 as `wrong-type`; a `json` tree map key that is not a string (`wrong-type`) or is nil
  (`null-not-allowed`); a `json` integer that is not shortest.
- **S4c-F8, `checkedAgainst`.** `objects.json` lists only `dotnet`; `dart-native` and `dart-wasm` are true for all 188 cases now
  (S4a-3).

### S4c choices of this implementation

- **S4c-1, the names are an argument.** `readMemberName(names, position)` and `endObject(names)` take the whole list of wire
  names of the type (position order), as the generated code holds them. The alternative, a stack of the names of the open
  objects in the reader, costs state and a push per object; the argument costs nothing and the list is a constant.
- **S4c-2, the comma is found by the byte before.** After `{` no comma is expected; after anything else one is. The reader
  looks at the byte it consumed last (`{` only ever ends an object opening, never a value), so it keeps no flag and a
  reader that starts in the middle of a nested value cannot disagree with itself.
- **S4c-3, resolved by OT-WIRE-542 (P25): the writer refuses every whole number of 2^63 or more.** A `JsonNumber` that is
  whole and of magnitude 2^63 or more is `range` on write, judged after `non-finite` and `integral-double`; the refusal
  writes nothing (`writeJsonValue` stays atomic). Every tree the writer accepts reads back identical. The MessagePack writer
  judges the same way, through the one `jsonNumberRefusal`. Vectors `json.write-refuse.integral-*` pass, and the old
  test that pinned the non-round-trip is replaced. The readers had to close the set too: S4c-14.
- **S4c-4, resolved by OT-WIRE-531 (P26): `$type` is a `string` slot.** A `$type` token that is not a string is
  `wrong-type` (number, `true`, `false`, array, object), `null` is `null-not-allowed`, and a string that names no declared
  case (`Square`, the empty string) is `union-tag`. A token that cannot start any JSON token keeps its own reason (`syntax`,
  or `under-read` for a cut literal). Vectors `union.refuse.json-type-is-*` pass.
- **S4c-5, a first key that is not `$type` is `union-tag` whatever it is,** the empty object included; a first key with an
  escape is `escaped-name` first because the name is scanned before it is compared (the first fault in the bytes wins).
- **S4c-6, a member name with any well-formed escape is `escaped-name`,** the canonical ones (`\n`, `\"`), the solidus and every
  `\uXXXX` included; a malformed escape (`\x`, `\u12`) is `syntax` and a cut one `under-read`, since those are faults of the
  token's own bytes (OT-WIRE-007). OT-WIRE-023 names the first case only (an escape that decodes to the expected name).
- **S4c-7, `1e400` in a `json` slot is `non-canonical-text`, `1e+309` is `range`.** That is the existing binary64 reader
  (OT-WIRE-203 before 204); the `json` kind adds nothing. `integral-double` cannot occur on JSON read: a binary64 text that is
  canonical and whole is an integer token, as P17 says. The reader has no dead branch for it.
- **S4c-8, `JsonObject` cannot be built out of order.** `JsonObject(entries)` throws an `ArgumentError` for a repeated or
  unordered key (`MapKeyOrder.compare`); `JsonObject.fromMap` sorts. A tree that exists can therefore be written; the
  reader builds the object through the same constructor, which re-checks the order it has just checked (a linear pass).
  `JsonArray` and `JsonObject` copy their input, so a caller cannot change a tree through the list it passed in.
- **S4c-9, `refuse` on both readers.** A refusal found by judging a value (`WireEnums.checkEnum`, `checkFlags`) had no way
  to end a read in S4b; generated code returning an enum member needs one. `MessagePackReader.refuse` is the same method,
  added because the enum and flags vectors run on MessagePack as well.
- **S4c-10, `writeJsonValue` is atomic and `writeObjectEnd` and friends are not.** A refused tree restores the writer; a
  refusal at the third member of an object leaves the first two written, as every list and map write does. A caller drops
  the text after a refusal.
- **S4c-11, `writeMemberName` does not order.** It takes the generated constant names (OT-WIRE-527: no escape, ASCII) and
  checks only for an unpaired surrogate. It is not `writeMapKey` with the order check off: a type's member order is its
  positions, not the byte order of its names.
- **S4c-12, `null-not-allowed` on write is an interpreter rule.** Generated Dart cannot hold a null in a non-nullable member.
  `ref.write-refuse.null-in-non-nullable` is run by the test interpreter, which checks the member's nullability before it
  calls the writer. A reader refuses `null` at a non-nullable member through the member's own reader.
- **S4c-13, the generic type arguments are the interpreter's.** OT-WIRE-522 says nothing on either wire names the
  arguments; the primitives know nothing of them, and the interpreter substitutes them into the member types.

- **S4c-14, the readers refuse a whole binary64 of 2^63 or more (`range`), on both wires (now spec: OT-WIRE-542, the P25
  reader flip; found by the fuzz test, S4c-F6).** `MessagePackReader.readJsonValue` and `JsonReader.readJsonValue` use the
  writers' own `jsonNumberRefusal`: NaN and the infinities are `non-finite` (MessagePack: from `readBinary64`), a whole number
  within int64 is `integral-double` (MessagePack only: a canonical JSON text of such a value is an integer token), and a whole
  number of 2^63 or more is `range`. This was built before the spec said it; the spec adopted it unchanged.
- **S4c-15, the tag of a MessagePack union.** OT-WIRE-531 says "a tag of another kind, and a tag that names no declared case"
  are `union-tag`. Implemented: no integer token (a string, nil, a boolean, an array) and an integer that is negative, 2^63 or
  more, or at least the number of cases are `union-tag`; `c1` is `syntax` (OT-WIRE-007, no token starts with it); a tag that is
  cut or not shortest keeps `under-read` or `non-shortest`, since those are faults of the token's own bytes. The vectors hold the
  string tag, the undeclared tag and the empty array only (S4c-F7).
- **S4c-16, depth before the member count (spec point P28: both ports chose this default and no vector pins it yet).** OT-WIRE-521 judges the length "after the header checks of OT-WIRE-011 and
  OT-WIRE-601"; OT-WIRE-603 puts the depth check after the same header checks and before the contents. `beginObject` and
  `readUnionStart` therefore refuse `depth` first, then the count. No vector separates them (the depth vector's object has the
  right count).
- **S4c-17, the MessagePack API.** An object is read with `beginObject(memberCount)` (the header checks plus the count) and
  closed with `endContainer()`; it is written with `writeArrayHeader(memberCount)`, because a method named for objects that
  only forwarded the call would be a layer without a job. A union is read with `readUnionStart(memberCounts)`, the member
  count of each case by tag, so that the count after the tag can be judged without the generated code doing it; it is written with
  `writeUnionStart(tag, memberCount)`. The JSON method names are kept where the wire has the same step (`readUnionStart`,
  `writeUnionStart`, `beginObject`, `readJsonValue`, `writeJsonValue`).
- **S4c-18, the interpreter checks the fixture's union `tag`** against the rank of the case id by UTF-8 bytes, as it checks
  `position`, and fails when they differ; the cases of a `UnionDef` are held in tag order.
- **S4c-19, a positional reader cannot see two members of one kind swapped** (the cost named in `messagepack-layout.md` § 3.4).
  The vectors `ref.golden.pair2-adjacent-strings` and `ref.refuse.leaf-blocks-swapped` pass; the property is the generator's,
  not the reader's.

### S4c performance (`benchmark/objects_benchmark.dart`, hand-written stand-ins for generated code; a loaded machine, load about 3)

VM numbers are the mean of two runs; dart2wasm is one run. "Before" is the unchanged JSON code at `722d719` (the MessagePack
paths did not exist before this slice, so they have no before); "after" is this slice. The JSON paths are unchanged within the noise
of the machine (the only change on them is one float check in the tree reader and the shared `jsonNumberRefusal`).

| Operation (bytes JSON / MessagePack) | VM JSON before | VM JSON after | VM MessagePack | wasm JSON | wasm MessagePack |
| --- | ---: | ---: | ---: | ---: | ---: |
| write `Flat5` (5 members, one binary16; 56 / 11) | 1300 | 1370 | 88 | 2370 | 133 |
| read `Flat5` | 2910 | 2880 | 151 | 4590 | 185 |
| write `Wide20` (20 members, int32 and string; 285 / 119) | 1860 | 1900 | 513 | 3060 | 1370 |
| read `Wide20` | 2120 | 2250 | 968 | 3180 | 965 |
| write union `Shape` (circle; 41 / 5) | 262 | 286 | 51 | 622 | 72 |
| read union `Shape` | 304 | 325 | 105 | 419 | 95 |
| write `json` tree of 100 nodes (502 / 305) | 3650 | 3580 | 2050 | 6230 | 2790 |
| read `json` tree of 100 nodes | 8640 | 8970 | 4830 | 15070 | 5710 |

All times are nanoseconds per operation. `Flat5` on JSON is dominated by its binary16 member (about 950 ns to write and 2400 ns to
read through the exact big-integer text algorithm of S4a-7); on MessagePack the same member is 14 ns and 37 ns, so a positional
`Flat5` is about 15 times faster to write and 19 times faster to read, and 5 times smaller. For an object without a float the
MessagePack side is 3.7 times (write) and 2.3 times (read) faster than JSON on `Wide20` on the VM, and 5 to 3 times on `Shape`.
The `Wide20` MessagePack read is bound by the 10 `String` allocations. The tree reader allocates a `String` per key, a node per
value and the lists, and checks every key against its predecessor (`dart:convert`'s `jsonDecode` of the same JSON text, as a yardstick only,
takes about 3700 ns on the VM and 7400 ns on dart2wasm, so the MessagePack tree read is about 1.3 times slower than that on the
VM and 1.3 times faster on dart2wasm).

## ST1: `UuidValue` everywhere and uuid map keys (spec `OpenTransport` lock 11, D20 and D21)

Evidence at spec `wp/st1-strong-types`: `wire.json` 314 and `objects.json` 192 of their cases pass, `generator-diagnostics.json`
30 of 30 are judged as the file says, on the Dart VM and on dart2wasm (the dart2js refusal test passes, 2 of 2).

- **ST1-1, `WireUuid` retires, `UuidValue` is the type.** `package:uuid` is a dependency of `open_transport` (a plain value
  type, not a codec: the wire path still has no third-party decoder). `readUuid` returns a `UuidValue` that holds the
  canonical lowercase text; `writeUuid` takes one and returns a `WireReason`. `packages/open_transport_uuid_value` is
  deleted: its two conversions have nothing left to convert, and an empty package would be a filler layer. The CI step that tested that package is removed from `.github/workflows/ci.yml`.
- **ST1-2, the writer takes the 128 bits from the text, in either case.** `UuidValue.raw` takes any string and
  `UuidValue.toBytes` repairs or zero-fills a wrong one, so the writer does not use it: it reads the 36 characters itself
  (hyphens in place, hex digits of either case) and writes the canonical lowercase form from the bits. A value built with
  `UuidValue.raw` from uppercase text is therefore written lowercase; a text that is no uuid (braces, no hyphens, a wrong
  length, a non-hex character) is `non-canonical-text` and nothing is written, never repaired. Default: as stated (the
  instruction of the task, "canonical lowercase from the 16 bytes regardless of how the UuidValue was built"). If flipped to
  refuse every non-lowercase `UuidValue` (as the retired adapter did): one condition in `uuidBitsOf`.
- **ST1-3, equality and hashing.** `UuidValue` compares and hashes its string, so a value read (always canonical lowercase)
  equals `UuidValue.fromString` of the same text, and a map keyed by `UuidValue` finds it. Two keys that hold the same bits
  in different case are two entries of a Dart `Map` and one key on the wire: the writer refuses the second as
  `duplicate-key` (by its bytes), which is what a sorted write of such a map needs.
- **ST1-4, the key readers and writers.** `readMapUuidKey` and `writeMapUuidKey` keep the previous key of the level as its
  canonical text and compare texts: for two canonical texts that is the comparison of the 16 bytes (OT-WIRE-513 proves it, and
  `test/bytes_uuid_test.dart` checks it for 50000 random pairs with the bytes 0x00, 0x7f, 0x80 and 0xff). A byte above 0x7f
  sorts after a byte below it, which a signed comparison would get wrong; two vectors per wire pin it.
- **ST1-5, the test interpreter.** `slotCodec` parses `map<uuid,V>` (the key written first); `MapValue` keys are a `String`
  or a `UuidValue`. The runner's `diagnose` judges `invalid-map-key` for any map key other than `string` or `uuid`, nested
  anywhere in a member type.
- **ST1-6, performance.** One rerun of `benchmark/objects_benchmark.dart` on the VM, load about 15: write `Flat5` 1317 ns (JSON)
  and 89 ns (MessagePack), read `Flat5` 2892 and 158, read union `Shape` 399 and 106, read `json` tree 9417 and 5182. The
  figures of S4c above are within the noise of the machine (the objects hold no uuid); the one change on the map-key path is a
  helper that returns the previous key.
- **ST1-7, the key order is exported (review round 1).** `MapKeyOrder.compareUuid(UuidValue, UuidValue)` compares the 16 bytes as
  unsigned values; the raw text of a `UuidValue` is not an order (`B0...` sorts before `a0...` as text). A value whose text is
  no uuid sorts before every uuid so a sort never throws. `writeUuid` and `writeMapUuidKey` are `@useResult` (`package:meta`
  becomes a dependency); the other writers keep their pre-existing signatures. A key built from uppercase text is written
  lowercase and reads back unequal to the original (design lock D7), stated on both writers.

## Slice S5: the Dart generator, phase 1 (`packages/open_transport_generator`)

Design note: `packages/open_transport_generator/docs/design/generator.md`. Each point has a recommended default, built in.
The spec repository was not edited.

### S5-Q1. Dart reserved words and core type names as wire member names

`catalog.md` OT-CAT-093 (final text of catalog format 1.0) refuses the reserved words of Dart (with `await` and `yield`) as wire
member names, enum member names, operation names and path parameter names, as `reserved-word`, and the type name `Function`;
the generator reports exactly that. It never renames a member (no naming policy, `catalog.md` section 10), so a word that
reached the emitter would be a reader defect, and the emitter fails loudly on one (`StateError`). OT-CAT-093 does not cover the
lower-case core type names: a field named `int`, `double`, `num`, `bool` or `dynamic` does not compile (`final int int;`: "'int' isn't
a type"), so the generator also refuses them as `reserved-word`. Recommended default: as built; the spec adds those five names to
OT-CAT-093 so `CatalogCheck` refuses them too. Flipped: a `$` suffix on the field (`class$`) would be a naming rule outside "the
first letter only".

### S5-Q2. `build_runner` runs by default

`dart_mappable` writes its part files with `build_runner`, so one command per app means the CLI runs it. Recommended
default: `build_runner: true`; `false` skips it and the CLI prints the command to run. An app that does not have
`build_runner` and `dart_mappable_builder` in its dev dependencies gets an error that names them.

### S5-Q3. Retired: a type argument is never a collection

The first build froze the collections of a type argument only on the read path and documented the hand-built case as a
limit; the review (quality B2, security B5) refused that limit. The generator cannot freeze a value of a type parameter at
run time (Dart generics are reified but cannot be taken apart: an unmodifiable `List<X>` needs the element type `X`, which a
generic `deepFreeze<T>` cannot name), so the owner decided that a closed generic use takes no list, map or bytes as a type
argument. The generator refuses it (`generic-argument-is-collection`, at the use, in a member, a parent or `closedUses`),
the generic classes need no freezing of a `T`-typed value, and the reader no longer pre-freezes anything. The one case left
is S5-Q13.

### S5-Q4. A read copies each collection once more

The reader builds a growable list and the constructor copies it into an unmodifiable list. Recommended default: as built
(two allocations per collection, correct on every path, including `copyWith`). Flipped: a private factory the reader
calls that adopts the list without a copy, which `dart_mappable`'s `copyWith` cannot use.

### S5-Q5. `obsolete` is a doc comment, not `@Deprecated`

A catalog `obsolete` message is written into the doc comment of the type, member or enum constant. `@Deprecated` would
make the generated codecs of the other files report `deprecated_member_use_from_same_package` (an info, and
`--fatal-infos` is the gate). Recommended default: as built; revisit when the generated code can be excluded from that lint
without an `ignore`.

### S5-Q6. `dart_mappable` could encode and decode a DTO in a second form (resolved: a refusing hook)

`generateMethods` limited to `copy | equals | stringify` generates no `toMap`, `fromMap`, `toJson` or `fromJson` on a DTO,
but the builder emits a public mapper per class (`XMapper extends ClassMapperBase<X>`) that registers itself in
`MapperContainer.globals`, and `XMapper.encodeJson`, `decodeJson`, `encodeMap`, `decodeMap` and the container's
`toJson`, `fromJson`, `toMap`, `fromMap` encode a DTO in `dart_mappable`'s own form and build one from text the strict reader
refuses (a number as text, a fraction, an unknown member: review security B4, quality N1).

**Spike, run first (`dart_mappable` 4.11, `build_runner` 2.16):** a class-level `hook:` (`@MappableClass(hook: Refuse())` with
`final class Refuse extends MappingHook` whose `beforeEncode` and `beforeDecode` throw) makes every encode and decode throw
for a plain class, an inherited class, a `sealed` union and its case, an abstract parent and a generic class: `encodeJson`,
`encodeMap`, `encodeValue`, `decodeJson<T>`, `decodeMap<T>`, `decodeValue<T>`, `MapperContainer.globals.toJson`, `toMap`,
`toValue`, `fromJson`, `fromMap`, `fromValue`, a list or a map of DTOs, and the polymorphic decode through the sealed base. The
hook is called only on the encode and decode paths (`InterfaceMapperBase.decoder` and `encoder`), so `copyWith`, `==`,
`hashCode` and `toString` (`equalsValue`, `hashValue`, `stringifyValue`, the copy-with machinery) work unchanged. One
detail: `decodeJson` without a type argument (`decodeValue<dynamic>`) returns the decoded JSON as a plain map, which is
`jsonDecode`, not a DTO.

**Second spike (round 3, NB1):** the class-level hook stops `encode`/`decode` of the mapper, but `instantiate(DecodingData)` and
the per-field `Field.encode` / `Field.decode` bypass the class hook: `TickMapper.ensureInitialized().instantiate(DecodingData({'count':
'5'}, DecodingContext()))` returned `Tick(count: 5)` from text. A field-level hook, `@MappableField(hook: SerializationRefused())` on
every generated field, stops them: `instantiate`, `Field.encode` and `Field.decode` throw the hook's refusal for a plain class, a
generic class (with its type arguments supplied through `DecodingContext(args:)`), a union case, an abstract parent, a class that
inherits fields (the hook is inherited with the field) and a class that extends a closed generic. Surfaces checked and left: the
protected `encode(value, shallow)` with the shallow option returns the values of the public getters in a map (no wire form, no
decode; the analyzer flags a call as `invalid_use_of_protected_member`); `ensureInitialized`, `MapperContainer.globals.use`,
`isEqual`, `Field.get` and `copyWith` carry no encoding or decoding. A fresh `MapperContainer(mappers: {...})` refuses like the global one.

Decision (owner round 2, point 4; round 3, NB1): keep `dart_mappable` and apply the hook to every generated class and to every generated
field (`serialization_refused.dart` holds `SerializationRefused`). The tests (`generated_mapper_refusal_test.dart`, on the VM and on dart2wasm) call every public
encode and decode entry point on DTOs of every shape and require a throw, and require `copyWith`, `==`, `hashCode` and
`toString` to work. Not covered, by nature: a hand-written decoder that reads a DTO's fields by name and calls the constructor
is code the app wrote.

### S5-Q7. Derived names that can collide

A type named `Flat5Codec` beside `Flat5`, or `Flat5Mapper`, `Flat5Mappable`, `Flat5CopyWith`, or two names whose snake
case is one file name, would produce two declarations of one name. The catalog's reserved list (OT-CAT-091) cannot hold
them because they depend on the other types. Recommended default: the generator refuses the catalog as
`generated-name-collision` at the pointer of the later type. Flipped: the spec adds the generated suffixes `Codec`,
`Mapper`, `Mappable`, `CopyWith`, `ValueCopy` to the one-namespace rule of OT-CAT-091 so `CatalogCheck` refuses it.

### S5-Q8. A union and its cases are one file

A Dart `sealed` class and its subtypes must be in one library, so the file of a union holds the union, its cases and every
abstract type between them. A case type used elsewhere is imported from the union's file. Recommended default: as built
(exhaustive `switch` over a union is the point of `sealed`). Flipped: `base` classes in one file per type, with no
exhaustiveness.

### S5-Q9. Flags are an extension type, so `1 as Permission` compiles

The `flags` row of `slots.json` says "extension type over int". An extension type cannot stop `int as Flags`, so a value with
undeclared bits can exist; the writer refuses it (`flags-mask`) and the reader never builds one. Recommended default: as
built (the slot table). Flipped: a `final class` with a private constructor, which is not what the table says.

**Flags ergonomics (owner request, round 4).** The flags type is a bit-set value type (README). Three facts the owner should know:
an extension type over `int` cannot override `toString` ("conflicts with Object member"), so the readable form is `describe()`
and `'$rights'` prints the integer; it is not an `Object` either (item 6 of S5-Q12); and `none` / `all` are generated only when
the catalog does not declare members of those names (`rich.catalog.json` declares `Permission.none` and `Mask64.all`), in which
case the declared member is the constant and `~` still complements within the OR of every declared member. A declared `none` must
be 0 and a declared `all` every declared bit, or the catalog is refused (`flags-member-named-none-nonzero`,
`flags-member-named-all-partial`): the other choice, keeping both under distinct names, would put two spellings of one set in the API.
The declared values of an enum or flags type are unordered in the catalog; the generator writes them ascending by value, then name,
so `values` lists the set members in that order.

### S5-Q10. `services` are read and ignored

The catalog's services, hubs and operations are client surface (S5b). The CLI prints the number of services it did not
generate and nothing refuses them. Recommended default: as built.

### S5-Q11. Retired: the catalog's `closedUses` replace the config key `generic_uses`

A template is closed by a type expression such as `Page<Note>`. Phase 1 first had a config key `generic_uses` for the closed uses
that only an operation names (the services are not read). The specification now carries them in the catalog itself
(`closedUses`, `catalog.md` OT-CAT-004, spec `4a4a000`), so the generator reads them there, the config key is gone, and a closed
use that members and parents already reach is refused as `redundant-closed-use`. Two of those cases need the services and are left
to `CatalogCheck`.

### S5-Q13. A collection type argument can still be written by hand

The catalog refuses `Page<list<uuid>>` (`generic-argument-is-collection`), so no generated codec, reader or client builds a
generic with a collection in a `T`. Dart's type system cannot forbid `Page<List<String>>(items: [['a']], total: 1)` in an
app's own code: the class is generic, `T` has no bound that excludes collections, and the generated class holds what it is
given. It is the one place where a `T`-typed value can be a mutable collection, and it is outside the catalog's types.
Recommended default: as built, documented in the README. Flipped: a scan of every `T`-typed value in the constructor that
throws an `ArgumentError` for an `Iterable` or a `Map` (a cost on every construction, including every read).

### S5-Q12. Spec gaps found (the spec repository was not edited)

1. **Lower-case core type names are not refused.** OT-CAT-093 refuses the reserved words of Dart, but a field named `int`,
   `double`, `num`, `bool` or `dynamic` does not compile (`final int int;`: "'int' isn't a type"). The generator refuses them as
   `reserved-word`; `CatalogCheck` accepts them. The same holds for a type parameter or enum member of those names.
2. **The reserved type names omit part of the runtime.** OT-CAT-091's list has the runtime names that the C# and Dart columns of
   `slots.json` mention, but not the other exports of `package:open_transport` (`WireReason`, `WireEnums`, `MapKeyOrder`,
   `JsonReader`, `JsonWriter`, `MessagePackReader`, `MessagePackWriter`, `JsonNull`, `WireException`, ...) nor the names the
   `dart_mappable` builder's output uses (`Field`, `Then`, `ClassMapperBase`, ...). The generator refuses them as
   `reserved-type-name`; a test pins the list against the runtime's exports and against every capitalised identifier in the
   generated and mapper files.
3. **The generated names depend on other types.** `Flat5` beside `Flat5Codec`, `Flat5Mapper`, `Flat5Mappable`, `Flat5CopyWith` or
   `Flat5ValueCopy` collides (S5-Q7); OT-CAT-091 cannot list them. The generator refuses it as `generated-name-collision`.
4. **A closed use that no member names had no home in the catalog.** Resolved by the spec's `closedUses` (S5-Q11).
5. **`uninhabitable-type` was not checked by the generator** and is since issue 73 (`CatalogCheck` stays the conformance validator of the catalog format).
6. **A flags value in Dart is not an `Object`.** The `flags` row of `slots.json` says "extension type over int"; an extension type
   without `implements` is not a subtype of `Object`, so a generic helper `T extends Object` cannot hold one. Not a defect of the
   row, noted for generators that compose codecs generically (the generated code does not).
7. **`catalog.md` OT-CAT-040's rank rule and the new case-id rule overlap.** Since the case id is the lower-cased case type name
   (`case-id-not-type-name`), the id carries no information the type name does not; the tag is then the rank of the type names
   lower-cased, which is a property worth one sentence.
8. **Catalog free text has no character rule.** Resolved: `catalog.md` OT-CAT-011 and `invalid-text` (spec `4a4a000`). The generator
   applies the same table (controls except line feed and tab, U+2028 and U+2029, bidirectional and other invisible formatting
   characters, private use, noncharacters, unpaired surrogates), at the same pointers, with the same limits (a title of 256
   single-line characters, the other texts of 4,096), and never looser. It also writes every line terminator as a line break and a
   Dartdoc directive (`{@template x}`, a leading `@`) inert.
9. **OT-CAT-091 covers type names, not type parameters.** `"parameters": ["String", "List", "Duration"]` generates code that
   does not compile. The generator refuses every reserved type name, the runtime's and `dart_mappable`'s names and the core
   types as a parameter name (`reserved-type-parameter-name`, spec `4a4a000`; `Function` as `reserved-word`).
10. **Nesting beyond OT-WIRE-600 is allowed by the catalog.** OT-CAT-052 bounds the text (4,096 characters), not the depth, so
    `list` nested 680 deep is a valid type that no value can have. The generator refuses more than 64 levels of lists, maps and
    generic uses as `type-nesting-too-deep`.
11. **Closed generics with a collection argument.** Resolved in the spec (`generic-argument-is-collection`, `4a4a000`): the fixtures
    no longer close a template with a list, so the generator reads the specification's own `objects` and `rich` catalogs and
    keeps no copy of them.

### S5-Q14. A long member type is a public alias, and a class has a type-text limit

The formatter's time grows steeply with the length of one line of nested type arguments: 20 members of 64 distinct levels took 22 s
(40 took more than a minute and a half, 80 more than five), because the type is written in the field, the constructor and the
initializer, and `dart_style` solves each line. Spike: `// dart format off` fences did not help (the formatter still processes the
fenced text); a private alias in a public member is the lint `library_private_types_in_public_api`, which no rule ignore may hide
(`analysis_options.yaml`). What works: a member type of more than 80 characters that mentions no type parameter is named by a
public alias `<Type><Member>` (`typedef BoxItems = _C41;`, documented) over a chain of private aliases, each naming only its own
constructor and its item, so the text is written once; 20 such members are formatted in about 4 s. The alias names are
chosen so that none is taken (below). A class whose type text (its member types, its base type, and for a template
its closed uses and their members) exceeds 8,192 characters is refused as `class-too-complex` at its type before anything is
written, and 8 MiB of unformatted source remains the outer bound (`output-too-large`, checked before formatting). The wall-clock
bounds are in `test/generator_slow_test.dart` (`dart test -P slow`); the default suite asserts the refusals and the bounded output.
The alias is `<Type><Member>`; when that name is taken (reserved, runtime, `dart_mappable` or core name, a kind's Dart type, a type,
derived or codec name of the catalog, a type parameter of the class, an earlier alias) it becomes `<Type><Member>Type`, then
`Type2`, `Type3`, going through the types sorted by name and each type's members sorted by position (the arrays of a catalog
are unordered, so no name depends on where an entry sits; review round 4, NB-C), claimed after every type and codec so an alias never moves a name of the catalog (review
round 3, NB-A: `Uint8.list` was `Uint8List`, `Local.date` was `LocalDate`, `Mappable.field` was `MappableField`).

The class limit bounds one class, not the catalog (about 1.6 s and 4 MB of source per class at the limit): the generator counts the
source it writes and stops with `output-too-large` as soon as the total passes 8 MiB (100 classes at the class limit: 160 s
before, about 4 s now), and the type text of all classes together is limited to 1 MiB (`catalog-too-complex`, before anything is
emitted; a 1,800-class catalog of 15 MiB is read and refused in about 6 s). The CLI checks the packages `build_runner` needs before
it writes a file. Recommended default: as built. Flipped: a larger limit, at the cost of a formatting time over ten seconds for one
class.

### S5 results

Spec `OpenTransport` main `4a4a000` (catalog format 1.0). The generated codecs of `objects.catalog.json` (with its `closedUses`):

| Vector file | Cases | Dart VM | dart2wasm | Failed |
| --- | ---: | ---: | ---: | ---: |
| `objects.json` (ref 59, union 26, enum 7, flags 6, generic 7, nullable 8, `json` 79) | 192 | 192 passed | 192 passed | 0 |

Of the 192, exactly 99 have a generated type as the slot, 9 have a hand-written list, map or nullable of the test support over
generated types (`list<Shape>`, `map<Shape>`, `nullable<Level>`, `nullable<Shape>` and the five 64-level lists), and 84 reach
only the runtime's own codecs (79 `json` trees, which generated code reads with `readJsonValue` and `writeJsonValue`, and five
`nullable<int32>` or `nullable<list<int32>>` slots); a test pins these numbers. Two write refusals (`enum.write-refuse.undeclared-value`,
`ref.write-refuse.null-in-non-nullable`) cannot be built as a generated value; the interpreter's refusal reason stands for them.
10,000 mutations of the goldens give the same reason (or the same re-encoded bytes) from the generated codecs and the interpreter.
`refusals.json`: 207 of 294 cases fall within the generator's checks and are reported exactly; the rest are services, operations
and rules the generator leaves to `CatalogCheck` (two `redundant-closed-use` cases need the services).
