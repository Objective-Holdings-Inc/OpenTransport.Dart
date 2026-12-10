# API shape of the strict codecs (slices S4a, S4b and S4c)

Status: decided for `open_transport` 0.1; the object, string and collection layers of later slices follow the same
shape. It mirrors the .NET implementation (`OpenTransport.NET`, `docs/design/api-shape.md`) so that the two read the
same bytes and name the same reasons.

## Refusals are values on the wire path

Every read and every write that can fail reports a `WireReason`: `WireReason.none` for success, otherwise exactly
one of the 28 reason codes of `spec/slots.json`, in the order of that table (a test pins them).

```dart
final reader = MessagePackReader(bytes);
final price = reader.readDecimal128(); // null after a refusal
if (price == null) {
  handle(reader.reason);
} else if (reader.finish() != WireReason.none) {
  // trailing-bytes
}
```

- A read returns the value, or null with `reader.reason` set. After a refusal the reader is finished: later reads
  return null and `reason` keeps the first refusal.
- A write returns the reason and writes nothing on a refusal; writes that cannot refuse (`writeInt64`,
  `writeUint64`, `writeInt128`, `writeUint128`, `writeDuration`) return nothing.
- The wire path never throws for hostile or damaged input: a refusal costs a returned enum, so a flood of bad
  bodies cannot become an exception storm.

## Helpers throw

The exact helpers have no wire to report on: value construction (`Decimal128.fromDatum`, `Int128.fromBigInt`),
conversion (`Decimal128.toDecimal64`), arithmetic (`addExact`, `divide`, `quantize`, ...) and strict parsing
(`Decimal128.parse`). They throw a `WireException` that carries the same `WireReason`, so a caller of
`a.addExact(b)` gets the reason a vector asserts (`range`, `non-finite`). A programmer error (a bit pattern outside
the width of its wrapper) throws a `RangeError`.

## The types

| Kind | Dart type | Representation |
| --- | --- | --- |
| `int8` to `int32`, `uint8` to `uint32` | `int` | range-checked by the reader and the writer |
| `int64`, `duration` | `int`, `Duration` | 64-bit on the VM and dart2wasm; dart2js is unsupported for 1.0 |
| `uint64` | `Uint64` | the 64 bits as an `int`; orders by the unsigned value |
| `int128`, `uint128` | `Int128`, `Uint128` | two 64-bit patterns; `toBigInt()` and `fromBigInt` |
| `binary16`, `binary32` | `Float16`, `Float32` | the raw IEEE bits; `toDouble()` is exact |
| `binary64` | `double` | native |
| `binary128` | `Float128` | two 64-bit patterns; `toDoubleRounded()` is the one lossy conversion |
| `decimal32`, `decimal64` | `Decimal32`, `Decimal64` | the raw BID bits; datum accessors; exact widening |
| `decimal128` | `Decimal128` | two 64-bit patterns; exact arithmetic with one rounding |

Wrappers can hold bit patterns the wire refuses (NaN, infinities, a decimal coefficient of 10^p or more): the
writers refuse them by name, which is what the `write-refuse` vectors assert. `==` on a float wrapper is by bits
(negative zero is not positive zero); `==`, `hashCode` and `compareTo` on a decimal are by value, as in C# (`1.50 == 1.5`),
and `sameDatum` is the identity of the bits that a round trip keeps.

## No configuration

There is no options type, resolver, converter, naming policy, context, switch or callback in the public surface,
and nothing public is mutable. `test/no_configuration_points_test.dart` resolves `lib/open_transport.dart` with the
analyzer and fails on any such name, callback parameter or setter, and on any change of the exported names.

## Platforms

The Dart VM and dart2wasm are the targets (design lock D4; spec D15); the browser target is dart2wasm only, and dart2js
is unsupported for 1.0 (owner decision, 2026-12-06, issue OpenTransport.Dart-archive#80): no dart2js build is a supported mode. `ensureExactIntegers()`
probes the `int` once and is how this package meets OT-WIRE-701: every reader, writer and 128-bit factory or conversion
calls it when it is created, and where the `int` is not exact it throws an `UnsupportedError` with a clear message,
before any value is read or written. The const `fromParts` constructors of `Int128` and `Uint128` cannot call it; a value
built there is refused when it is converted or when a reader or writer is created for it. `test/dart2js_refusal_test.dart`
checks the guard in Chrome, and `generated_dart2js_refusal_test.dart` does the same for generated codecs.

No reflection, no `dart:mirrors`, no `dart:convert` on the wire path (the tests use it to read the vector files),
no `package:decimal`, `msgpack_dart`, `pro_mpack` or `dart_mappable`.

## Slice S4b: strings, bytes, uuid, dates and times, lists, maps and nullables

The shape of S4a holds: a read returns the value or null with `reason` set and the reader finished; a write that can
refuse returns the `WireReason` and writes nothing.

| Kind | Dart type | Representation |
| --- | --- | --- |
| `boolean` | `bool` | `c2` / `c3`, `false` / `true` |
| `string` | `String` | `str` in the shortest header (strict UTF-8), a JSON string with the canonical escapes |
| `bytes` | `Uint8List` | `bin` in the shortest header, padded standard base64 |
| `uuid` | `UuidValue` (`package:uuid`) | fixext 16 code `0x11`, lowercase canonical text; the reader returns the canonical lowercase value |
| `date` | `LocalDate` | year, month, day; the text `yyyy-MM-dd` |
| `time` | `LocalTime` | microseconds since midnight; the text `HH:mm:ss.ffffff` |
| `datetime` | `OffsetDateTime` | UTC epoch microseconds and offset minutes; strict RFC 3339 text with 6 fraction digits |
| `duration` | `Duration` | int64 microseconds (S4a) |
| `list`, `map`, `nullable` | `List<T>`, `Map<String, T>`, `T?` | headers and items in the readers and writers below |

`MessagePackReader` and `JsonReader` have the same names for every scalar (`readBoolean`, `readString`, `readBytes`,
`readUuid`, `readDate`, `readTime`, `readDateTime`, `readInt32` ... `readDecimal128`), and so do `MessagePackWriter` and
`JsonWriter` (`writeX`).

```dart
// MessagePack                                    // JSON
final count = reader.readArrayHeader();           var more = reader.readArrayStart();
for (var i = 0; i < count!; i++) { ... }          while (more!) { ...; more = reader.readArrayNext(); }
reader.endContainer();                            // readArrayNext closes the list at `]`
```

- **Nullable.** `consumeNull()` consumes `c0` or `null` and returns true; on false the bytes are left for the inner
  reader, and an `under-read` is recorded when no byte is left. The writers have `writeNull()`.
- **Maps.** `readMapKey()` and `writeMapKey(key)` judge the order against the previous key of their level (kept by the
  reader or writer), `MapKeyOrder.compare` orders keys by UTF-8 bytes. `readObjectStart` / `readObjectNext` and
  `writeObjectStart` / `writeObjectEnd` are the JSON braces. A map with uuid keys (OT-WIRE-513) uses `readMapUuidKey()`
  and `writeMapUuidKey(UuidValue)` instead: the key is judged as a uuid, then against the previous key by its 16 bytes
  (the order of the canonical texts), and the key of a `Map<UuidValue, V>` is the `UuidValue` itself. Sort the keys of such a map
  with `MapKeyOrder.compareUuid`, which compares the 16 bytes as unsigned values; never by `UuidValue.uuid`, because a
  `UuidValue` keeps the text it was built with and `B0...` sorts before `a0...` as text but after it by its bytes. Two keys of
  the same bits are `duplicate-key`. `writeUuid` and `writeMapUuidKey` are `@useResult`: they return a `WireReason`, and a
  value built from uppercase text is written as the lowercase uuid and reads back as the lowercase `UuidValue`, which is not
  equal to the original (design lock D7).
- **Depth.** Every list and map opens one level; the 65th is `depth`, judged at the header (MessagePack, after the header
  checks of OT-WIRE-007) or at the bracket (JSON), on write with nothing written (OT-WIRE-600, 603).
- **Counts.** A header whose count needs more bytes than remain is `under-read` before anything is allocated
  (OT-WIRE-601).
- **Misuse.** A close with nothing open, or a map key outside a map, throws a `StateError`.
- **Enums.** `WireEnums.checkEnum(value, declared)` and `checkFlags(value, declared)` judge the integer read with the
  underlying kind's reader.
- **The date and time types hold no `DateTime`.** `LocalDate.epochDays`, `LocalTime.microsecondOfDay`,
  `OffsetDateTime.utcEpochMicroseconds` and `offsetMinutes` are the exact conversions; a finer value is refused where it
  is built (`fromNanosecondOfDay`, `fromEpochNanoseconds`). `DateTimeToWire`, `OffsetDateTimeToDart` and `LocalDateToDart`
  are the one named place where a `DateTime` appears.
- **The uuid type is `UuidValue` of `package:uuid`** (design lock D7, `OpenTransport` D20): `WireUuid` and the adapter package are gone, and the package depends on `package:uuid`.
- **Public surface.** `JsonNumberWriter` is now `JsonWriter` (one buffer, every kind); `JsonNumberReader` stays as the
  judge of one number token that `JsonReader` calls.

## Slice S4c: objects, unions and `json` values on JSON and MessagePack

The primitives below are what the generated code of slice S5 calls: there is no interpreter, no reflection and no type
registry in `lib`. The shape of S4a and S4b holds: a read returns the value (or `true`) and sets `reason` on a refusal and
finishes the reader; a write returns the `WireReason`. The JSON form is a name-keyed object, the MessagePack form is
positional (OpenTransport design lock D19), and the two are read and written by the same method names where the wire
allows.

```dart
// An object type: the wire names are a constant of the generated code, in position order (OT-WIRE-523).
const names = ['alpha', 'beta', 'delta', 'epsilon', 'gamma'];

WireReason write(JsonWriter w, Flat5 v) {
  var r = w.writeObjectStart();                  // `{`, one level
  if (r != WireReason.none) return r;
  r = w.writeMemberName('alpha');                // `"alpha":`
  ...                                            // the member's own writer; a null member is writeNull()
  w.writeObjectEnd();
  return WireReason.none;
}

Flat5? read(JsonReader r) {
  if (!r.beginObject() || !r.readMemberName(names, 0)) return null;
  final alpha = r.readInt32();                   // the member's own reader
  if (alpha == null || !r.readMemberName(names, 1)) return null;
  ...
  return r.endObject(names) ? Flat5(...) : null; // `}`; an entry before it is unknown-member or duplicate-key
}
```

JSON (`JsonReader`, `JsonWriter`):

| Wire | Reader | Writer |
| --- | --- | --- |
| Object of a declared type | `beginObject()`, `readMemberName(names, position)`, `endObject(names)` | `writeObjectStart()`, `writeMemberName(name)`, `writeObjectEnd()` |
| Union value | `readUnionStart(caseIds)` returns the case index, then the members of the case as above | `writeUnionStart(caseId)`, then the members, `writeObjectEnd()` |
| `json` tree | `readJsonValue()` | `writeJsonValue(tree)` |
| Nullable ref or member | `consumeNull()`, then the inner reader | `writeNull()` or the inner writer |
| A refusal found outside the reader | `refuse(reason)` | the writer returns the reason |

MessagePack (`MessagePackReader`, `MessagePackWriter`): an object is an array of one item per member in position order and a
union is an array of the case tag and the members of the case, so there are no names and no separators to place.

```dart
// An object type: N members are an array of exactly N items, member i at position i (OT-WIRE-520).
WireReason write(MessagePackWriter w, Flat5 v) {
  var r = w.writeArrayHeader(5);                 // the object is its array header; one level
  if (r != WireReason.none) return r;
  r = w.writeInt32(v.alpha);                     // item 0, ... the member's own writer; a null member is writeNull()
  ...
  w.endContainer();
  return WireReason.none;
}

Flat5? read(MessagePackReader r) {
  if (!r.beginObject(5)) return null;            // the header, then the count: too few is missing-member, too many unknown-member
  final alpha = r.readInt32();                   // the member's own reader, in position order
  if (alpha == null) return null;
  ...
  r.endContainer();
  return Flat5(...);
}
```

| Wire | Reader | Writer |
| --- | --- | --- |
| Object of a declared type | `beginObject(memberCount)`, the members in position order, `endContainer()` | `writeArrayHeader(memberCount)`, the members in position order, `endContainer()` |
| Union value | `readUnionStart(memberCounts)` returns the tag, then the members of that case, `endContainer()` | `writeUnionStart(tag, memberCount)`, then the members, `endContainer()` |
| `json` tree | `readJsonValue()` | `writeJsonValue(tree)` |
| Nullable ref or member | `consumeNull()`, then the inner reader | `writeNull()` or the inner writer |
| A refusal found outside the reader | `refuse(reason)` | the writer returns the reason |

- **MessagePack objects.** `beginObject(memberCount)` reads the array header with every check of an array header
  (`under-read`, `non-shortest`, a count beyond the bytes left, `depth`: OT-WIRE-007, 601, 603) and then compares the count with
  the type's member count: fewer is `missing-member`, more is `unknown-member`, and no item is read or skipped (OT-WIRE-521).
  A `map` or any other token is `wrong-type` and `c0` is `null-not-allowed`; a nullable member starts with `consumeNull()`, so
  `c0` at a member that is not nullable is refused by the member's own reader. A type without members is `90`. There is
  no writer method for an object's header: it is `writeArrayHeader(memberCount)`, and the members follow in position order.
  Positions are the ranks of OT-WIRE-523, a constant of the generated code; nothing in `lib` knows a name.
- **MessagePack unions.** `readUnionStart(memberCounts)` takes the member count of each case, indexed by tag (the rank of
  the case id by UTF-8 bytes). It reads the array header, then the tag, and returns the tag: an empty array, a tag token that
  is no integer (a string, nil, a boolean, an array), a negative tag and a tag with no case are `union-tag`; a tag that is
  cut or not shortest is refused for that reason; `c1` is `syntax`. Then the count after the tag is compared with
  `memberCounts[tag]` as for an object. The union is one level, as on JSON. `writeUnionStart(tag, memberCount)` writes the
  array header of `1 + memberCount` items and the tag in the uint family; a negative tag is a `RangeError` (a bug of the generated
  code).
- **MessagePack `json` trees.** `readJsonValue()` reads `nil`, `c2` / `c3`, the int family within int64, `cb`, `str`, `array` and
  `map`; keys are judged as a `map`'s (`duplicate-key`, `unsorted-key`), every container is a level, `bin`, every ext and a float
  32 are `wrong-type`, an integer above int64 is `range`, NaN and the infinities are `non-finite`, and a float that holds an
  integer is refused: within int64 `integral-double` (OT-WIRE-541), of 2^63 or more `range` (the writer refuses it, OT-WIRE-542, so a
  reader that took it would break OT-WIRE-001). `writeJsonValue(tree)` is atomic like the JSON one: a refusal restores the bytes
  and the open levels. `jsonNumberRefusal` (internal) is the one judgement of a tree number for both writers and both readers.

- **JSON objects.** `readMemberName` takes the names of the whole type and the position it expects, so it can tell the faults
  of OT-WIRE-526 apart without a lookup table: the name expected is read and compared by bytes (no `String` is built on
  the success path); any other name is looked up in `names` and is `unknown-member` (not declared, a different case
  included), `duplicate-key` (declared at an earlier position) or `member-order` (declared at a later one). A `}` where a
  member is expected is `missing-member`; an entry after the last member is `unknown-member` or `duplicate-key`. The first
  fault in the text decides. The comma, the quotes and the `:` belong to the primitives, so a generated reader cannot
  forget one. A member name that holds any escape is `escaped-name` (OT-WIRE-023). The generated code calls
  `readMemberName` for position 0, 1, ... and `endObject` after the last, also for a type with no members. Every member
  is always written, a null as `null` (OT-WIRE-551). `writeMemberName` does not check an order: the order of an object is
  the type's, and the bytes' order is for maps (`writeMapKey`).
- **JSON unions.** `readUnionStart` reads `{`, a first key that must be `$type`, and its string value, and returns the index of
  the case id in `caseIds` (the generated list); a first key that is another or absent, a `$type` that is no string and an
  undeclared id are `union-tag`. One union value is one level of nesting; the case members do not add another. The members
  that follow are read as an object's, and the comma after the tag is taken by `readMemberName` or `endObject`.
- **`json` values.** (both wires) `JsonValue` is a sealed tree (`JsonNull`, `JsonBoolean`, `JsonInteger`, `JsonNumber`, `JsonString`,
  `JsonArray`, `JsonObject`), immutable, with `==` by value. A `JsonInteger` holds an int64 and a `JsonNumber` a binary64;
  they are different values. A `JsonObject` holds its entries in the one wire order (ascending by UTF-8 bytes):
  `JsonObject(entries)` takes them in that order and throws an `ArgumentError` for a repeat or an unordered key, and
  `JsonObject.fromMap` sorts. The writer never sorts (S4b-6) and refuses nothing about order because a built object cannot
  be out of order. On read, a number token without `.`, `e` or `E` is an int64 (`range` outside it, `non-canonical-text`
  for `-0`) and any other is a binary64 in its shortest-digits text (`non-canonical-text` otherwise); keys are judged as
  those of a map (`duplicate-key`, `unsorted-key`). On write a `JsonNumber` that is NaN or an infinity is `non-finite`
  and one that is an integer within int64, negative zero included, is `integral-double` (OT-WIRE-541), and a whole number of
  2^63 or more is `range` (OT-WIRE-542); a reader refuses the same values (`range` for `1e+21`).
- **A refused tree writes nothing.** (both wires) `writeJsonValue` restores the text, the depth and the comma state it found, so a
  refusal in the middle of a tree leaves the writer as it was. The object and union writers refuse at the member, as the
  list and map writers do: after a refusal the caller drops the text (`clear()`).
- **Depth.** (both wires) `beginObject`, `readUnionStart`, `readArrayStart`, `readObjectStart` and the writers' starts each open one
  level; the 65th is `depth` at its opening bracket, on read and on write (OT-WIRE-600, 603, 604). The levels of the slot
  and of a tree add up.
- **`refuse`.** The readers return values, so a judgement made outside them (`WireEnums.checkEnum`, `checkFlags`) needs a
  way to end the read: `reader.refuse(WireReason.undeclaredEnum)` records the reason, finishes the reader and returns null.
  `WireReason.none` is a programmer error (`ArgumentError`).
- **The type system keeps a null out of a non-nullable member** of generated code, so `null-not-allowed` on write exists
  only in the test interpreter, which plays that part; the readers refuse `null` where a non-nullable member is read.

## The runner

`test/support` holds a catalog-driven interpreter in the test code only (`catalog.dart`, `object_codecs.dart`,
`slot_codecs.dart`): it reads `objects.catalog.json` (a catalog document, with a small lossless JSON reader of its own in `lossless_json.dart`, since `dart:convert` holds an integer beyond 2^63 as a `double`) and drives the primitives above for the object types (with
parents and closed generics), enums, flags, unions and `json` trees named by `objects.json`, on both wires. It computes the rank
of OT-WIRE-523 for every fixture member and the tag of OT-WIRE-530 for every union case, and fails when the fixture's
`position` or `tag` differs (`Catalog.parse` throws), and it runs `generator-diagnostics.json` as a pure function of the same
rule. Nothing of it is in `lib`. Every case ends as passed, out-of-scope (a kind without a codec, or `fixed96`) or failed; a
case a file marks `pending-owner` would be reported with its id and never run, and the tests assert that none is (design lock
D19). `test/support/hand_written.dart` holds the code the generator will emit for `Flat5`, `Wide20` and the union `Shape` on
both wires, so the tests and the benchmark use the primitives the way generated code does.
