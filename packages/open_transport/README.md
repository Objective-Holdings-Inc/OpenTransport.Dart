# open_transport

The runtime package of [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport) for Dart
and Flutter. Targets the Dart VM and dart2wasm.

This release holds the strict numeric core:

- IEEE 754 value types for the kinds Dart has no native type for: `Uint64`, `Int128`, `Uint128`,
  `Float16`, `Float32`, `Float128`, `Decimal32`, `Decimal64` and `Decimal128`, with exact conversions.
- Exact `Decimal128` arithmetic with one rounding (`addExact`, `subtractExact`, `multiplyExact`,
  `divide`, `quantize`, `round`, `compareTo`) that never goes through a `double`.
- A strict MessagePack reader and writer (`MessagePackReader`, `MessagePackWriter`) and a lossless
  strict JSON number reader and writer (`JsonNumberReader`, `JsonNumberWriter`).

Every type has exactly one wire form. A reader returns null and sets a named `WireReason` for every
other form; nothing is configurable.

```dart
final writer = MessagePackWriter()..writeDecimal128(Decimal128.parse('1.50'));
final reader = MessagePackReader(writer.toBytes());
final price = reader.readDecimal128(); // 1.50, the exponent included
assert(reader.finish() == WireReason.none);
```

A debug build compiled with dart2js is not supported: its `int` is a double. Call
`ensureExactIntegers()` from `main` to fail early; every reader and writer calls it too.
