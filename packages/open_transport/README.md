# open_transport

The runtime package of [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport) for Dart
and Flutter. Targets the Dart VM and dart2wasm.

This release holds the strict value codecs: numbers, booleans, strings, bytes, uuids, dates and times, lists, maps,
nullables, and the object, union and `json` primitives that generated code calls, on MessagePack and JSON. A
MessagePack object is an array of one item per member in position order and a union is `[case rank, members...]`;
the JSON form keeps the member names in the same order.

The numeric core:

- IEEE 754 value types for the kinds Dart has no native type for: `Uint64`, `Int128`, `Uint128`,
  `Float16`, `Float32`, `Float128`, `Decimal32`, `Decimal64` and `Decimal128`, with exact conversions.
- Exact `Decimal128` arithmetic with one rounding (`addExact`, `subtractExact`, `multiplyExact`,
  `divide`, `quantize`, `round`, `compareTo`) that never goes through a `double`.
- A strict MessagePack reader and writer (`MessagePackReader`, `MessagePackWriter`) and a lossless
  strict JSON reader and writer (`JsonReader`, `JsonWriter`, with `JsonNumberReader` as the judge of one
  number token).
- Value types with no `DateTime` behind them: `LocalDate`, `LocalTime` and `OffsetDateTime`. A uuid is the
  `UuidValue` of `package:uuid`, as a member and as a map key: the reader returns the canonical lowercase value, and the
  writer writes the canonical lowercase text from the 128 bits whatever the case the value was built with. Decimals
  compare and hash by value (`1.50 == 1.5`); `sameDatum` is the identity of the bits.

Every type has exactly one wire form. A reader returns null and sets a named `WireReason` for every
other form; nothing is configurable.

```dart
final writer = MessagePackWriter()..writeDecimal128(Decimal128.parse('1.50'));
final reader = MessagePackReader(writer.toBytes());
final price = reader.readDecimal128(); // 1.50, the exponent included
assert(reader.finish() == WireReason.none);
```

```dart
final writer = MessagePackWriter()
  ..writeString('héllo')
  ..writeDateTime(OffsetDateTime.parse('2026-11-15T14:30:00.000000Z'));
```

A debug build compiled with dart2js is not supported: its `int` is a double. Call
`ensureExactIntegers()` from `main` to fail early; every reader and writer calls it too.
