# open_transport

The runtime package of [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport) for Dart
and Flutter. Targets the Dart VM and dart2wasm.

This release holds the strict value codecs: numbers, booleans, strings, bytes, uuids, uris, dates and times, lists, maps,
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

## `uri`

A `uri` slot is a `UriValue`: the text as it is on the wire, beside the `dart:core` `Uri` built from it
(`value.text`, `value.uri`). The wire form is the form of a string (a MessagePack `str`, a JSON string; no ext code).
`UriValue.parse(text)` builds a value, and `reader.readUri()` and `writer.writeUri(value)` read and write it.

Why a wrapper: `Uri.parse` accepts a space and normalizes (`HTTP://EXAMPLE.com/a%7e` becomes `http://example.com/a~`,
a default port is dropped), so `Uri.toString()` is not the text that was read, and the wire has one form
(OT-WIRE-422): the reader returns the text it read and the writer writes `value.text`, never `value.uri`. Equality is
the equality of the text, byte for byte: `HTTP://Example.com` and `http://example.com` are two values, which is not what
`Uri ==` says. The reader judges the text with the grammar of `number-text.md` section 9 before it builds the `Uri`;
there is no lenient parse and no option.

What the reader refuses (OT-WIRE-420, OT-WIRE-421), with the reason of each: a token that is not a string
(`wrong-type`), a payload that is not UTF-8 (`invalid-utf8`), a text of more than 8,192 bytes (`too-long`, judged on the
declared length before any byte of a MessagePack payload is read), and a text outside the grammar
(`non-canonical-text`): not an absolute URI with an authority (`mailto:a@b`, `urn:isbn:1`, `/a/b`, the empty string), a
scheme of one character or of more than 64, one of the schemes `data`, `file`, `mailto`, `net.pipe`, `news`, `uuid` and
`vsmacros` in any case, a user name before the host, a host that is not a hostname or a bracketed IPv6 address, an empty
or too large port, a space or any control character, non-ASCII, a `%` that is not followed by two hex digits. A JSON
escape in the string is `non-canonical-text`. A `uri` is never a map key, a path parameter or a `clientDefault`.
`UriValue.parse` throws a `WireException` with the reason a writer refuses the text for (`unpaired-surrogate`, then
`too-long`, then `non-canonical-text`), so a `UriValue` can always be written.

**The check is of syntax only; it does not say that a link is safe.** It accepts every other scheme, so
`javascript://example.com/%0aalert(1)` is a `uri`; it accepts a host that other parsers read as an address (`127.1`,
`0x7f.1`, `0`); it accepts `/x/%2e%2e/admin`, which several parsers read as `/admin`, and a percent-encoded NUL or line
break. It refuses a user name (`https://good.example@evil.example/`). A program that opens, fetches or redirects to a
value MUST allow-list after its own parse and never match the text by prefix:

```dart
final uri = value.uri; // the parse of value.text; judge this, not value.text
final allowed =
    (uri.scheme == 'https') && trustedHosts.contains(uri.host); // the scheme and the host of the parse
```

The same rule is how this package judges an address it is given (`BaseAddress.resolve`: scheme, host and no user
information); the full statement is OT-WIRE-420 of the specification.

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
is a double, and no dart2js build is a supported mode. The libraries of this package
still compile with dart2js, because Flutter's web build also builds the dart2js fallback of a `--wasm` build; a JavaScript run is
refused at run time. The `ensureExactIntegers()` guard is how this package meets OT-WIRE-701: every
reader and writer calls it when it is created (an application may also call it from `main`), and where `int` is not
exact it throws a clear `UnsupportedError` before any value is read or written.
`dart test -p chrome test/dart2js_refusal_test.dart` checks it (in the repository, not in the pub.dev archive).

## License

`open_transport` is **source-available** under the
[Objective Holdings Source-Available License 1.0](https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/blob/main/LICENSE.md) (`LicenseRef-Objective-Holdings-SAL-1.0`). It is not open
source.

- **Free to use** as a dependency of your own product or service, for individuals and for organizations whose group
  (the organization plus every company it controls, is controlled by, or shares control with), in its last completed
  fiscal year, had gross revenue of US$30 million or less **and** raised US$30 million or less in equity or debt
  financing.
- **Commercial license required** if either figure is above US$30 million. You have 90 days after the end of the fiscal
  year in which you crossed it. Contact `licensing@<DOMAIN — PLACEHOLDER, owner to fill>`.
- **No forks, ports or competing libraries**, for anyone, except a temporary fork used only to send us a pull request.
- **Contributions welcome** under our [Contributor License Agreement](https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/blob/main/CLA.md). See [CONTRIBUTING.md](https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/blob/main/CONTRIBUTING.md).

This summary is not the license. [LICENSE](https://github.com/Objective-Holdings-Inc/OpenTransport.Dart/blob/main/LICENSE.md) is the binding text.

Versions published before `<EFFECTIVE DATE — PLACEHOLDER, owner to fill>` (up to commit `9303399e68d0abe3a4490d9e7ba19cd9ea96cb9d`) were released under the MIT License and remain
under it, for those versions only.

### The specification is free to implement

The OpenTransport **specification** (the text and data files in `spec/`, `catalog/`, `vectors/`,
`conformance/scenarios/`, `conformance/captures/` and `conformance/catalog/` of the
[OpenTransport repository](https://github.com/Objective-Holdings-Inc/OpenTransport)) is licensed separately under the
Objective Holdings Specification License 1.0 (`LicenseRef-Objective-Holdings-Spec-1.0`, [SPEC-LICENSE.md](https://github.com/Objective-Holdings-Inc/OpenTransport/blob/main/SPEC-LICENSE.md)).
Anyone may build their own implementation, in any language and under any license, for free, with no revenue or funding
test. Credit the specification, do not claim our endorsement, and call an implementation "compatible with OpenTransport
`<version>`" only if it implements every mandatory requirement of that version and passes its published conformance
vectors. Do not use "OpenTransport" in your product or package name.

The specification license gives **no right to our code**. The validators, tools and reference implementations (`src/`,
`tools/`, `Scripts/` of the OpenTransport repository, the conformance runner, and the `OpenTransport.NET`, `OpenTransport.Dart` and
`OpenTransport.Quic` repositories) stay under the source-available license above, so write your implementation from the
specification, not from our code.
