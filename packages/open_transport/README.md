# open_transport

The runtime package of [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport) for Dart
and Flutter. Targets the Dart VM and dart2wasm.

This release holds the strict value codecs: numbers, booleans, strings, bytes, uuids, dates and times, lists, maps,
nullables, and the object, union and `json` primitives that generated code calls, on MessagePack and JSON. A
MessagePack object is an array of one item per member in position order and a union is `[case rank, members...]`;
the JSON form keeps the member names in the same order.

It also holds the session layer of `spec/session.md` as `package:open_transport/session.dart` (the Dart twin of
`OpenTransport.Session`), over an abstract duplex (a control stream, opened streams, and datagrams; no native QUIC or
WebTransport in this slice): the strict frame codec, `CONNECT` checks, `AUTHENTICATE` / `REFRESH` in the spec's order,
a client refresh scheduler on an injectable clock, and a credential validator the library never parses.
`SessionOptions.idleTimeout` and `keepAliveInterval` (and the client twins) are validated to OT-SES-021 and carried
for the native binding to apply. Serialization stays in `package:open_transport/open_transport.dart` with no
configuration points (design lock D10).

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

The address of a service is injected, never defaulted: `BaseAddress.resolve` in `package:open_transport/session.dart`
takes an explicit `Uri`, else the environment value `OT_BASE_ADDRESS`, else the configuration value
`OpenTransport:BaseAddress`, and throws a `BaseAddressException` that names all three when none is set. One rule judges the source that is set:
scheme `https` or `wss` (`ws` only for a loopback host), a host, no userinfo, query, fragment or port 0, no control
character. The VM and
browser packages read their own environment (`nativeBaseAddress`, `browserBaseAddress`).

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
