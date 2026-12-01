# API shape of the strict codecs (slices S4a and S4b)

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
| `int64`, `duration` | `int`, `Duration` | 64-bit on the VM and dart2wasm; refused at start-up on dart2js |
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

The Dart VM and dart2wasm are the correctness targets (design lock D15). `ensureExactIntegers()` probes the `int`
once; every reader, writer and 128-bit type calls it when it is created. Under dart2js it throws an
`UnsupportedError` with a clear message (`test/dart2js_refusal_test.dart` runs that in Chrome).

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
| `uuid` | `WireUuid` | two 64-bit patterns; fixext 16 code `0x11`, lowercase canonical text |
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
  `writeObjectStart` / `writeObjectEnd` are the JSON braces.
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
- **The uuid type holds no uuid package.** `package:open_transport_uuid_value` converts to and from `UuidValue`.
- **Public surface.** `JsonNumberWriter` is now `JsonWriter` (one buffer, every kind); `JsonNumberReader` stays as the
  judge of one number token that `JsonReader` calls.
