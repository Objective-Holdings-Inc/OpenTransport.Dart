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
- `package:open_transport/decimal.dart`: exact conversions between `Decimal128` and the `Decimal` of
  `package:decimal` (`toDecimal`, `toDecimal128`). The slot stays a `Decimal128`, in generated DTOs too: a
  `Decimal` holds a value only, and the wire keeps the datum (`1.50` is not `1.5`, OT-WIRE-303). A `Decimal`
  that no decimal128 holds is refused (`range`); nothing rounds. No reader or writer uses `package:decimal`.
  For untrusted text use `parseDecimalText`, which never builds a `Decimal`: `toDecimal128` on a value with
  many fraction digits is slow inside `package:decimal`.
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

The browser target is dart2wasm only. **dart2js is unsupported for 1.0** (owner decision, 2026-12-06): its `int`
is a double, and no dart2js build is a supported mode. The session layer (`package:open_transport/session.dart`)
does not compile with dart2js. The `ensureExactIntegers()` guard is how this package meets OT-WIRE-701: every
reader and writer calls it when it is created (an application may also call it from `main`), and where `int` is not
exact it throws a clear `UnsupportedError` before any value is read or written.
`dart test -p chrome test/dart2js_refusal_test.dart` checks it.
