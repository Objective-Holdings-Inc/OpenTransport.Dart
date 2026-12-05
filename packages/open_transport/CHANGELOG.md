# Changelog

## 0.1.0

- `SessionLimits.sessionBufferedBytes` (16 MiB, OT-SES-930 and OT-SES-950) and
  `SessionLimits.webSocketSilenceSeconds` (30 s, OT-SES-940), for the WebSocket binding
  (`package:open_transport_websocket`, issue 38).

- The base address is injected and never defaulted (issue 31, the contract of OpenTransport.NET issue 74).
  `BaseAddress.resolve` in `package:open_transport/session.dart` takes an explicit `Uri`, else the environment value
  `OT_BASE_ADDRESS`, else the configuration value `OpenTransport:BaseAddress`. An empty or whitespace-only string is
  not set. The first source that is set is judged by one rule, the one of OpenTransport.NET: scheme `https` or `wss`,
  `ws` only for a loopback host (an injected address cannot make a session cleartext to a remote host), a host, no
  userinfo, no query, no fragment, no port 0, and no control character in a string (a trailing newline included). A
  refusal names the source, does not fall through to the next, and never shows the value or its host. With none set
  it names all three. The connectors still take `https` only and refuse the rest themselves; the rule is for a
  later WebSocket path. Nothing is cached. A source scan test fails on a default host name, a loopback or wildcard address or a fixed
  port in any package, fixture, golden or doc.

- A fault in a credential validation closes the session `internal-error` with the code name only and no `PROBLEM`
  (OT-SES-227, OT-SES-261). `SessionServer` bounds the validation of `AUTHENTICATE` by the handshake budget counted from
  the session being established (the one handshake timer; an `AUTHENTICATE` that has not arrived is still
  `handshake-timeout`), bounds the validation of a `REFRESH` by the new `SessionOptions.refreshValidationDeadline`
  (default 10 s, above zero and at most 30 s; it was the handshake timeout), discards a late result, and closes the same
  way when the validator or the refresh policy throws, including a validator that fails with `SessionCancelled`. It no
  longer writes a `PROBLEM` 500 first. A validator or a policy that blocks its caller synchronously cannot be
  interrupted on one isolate (the spec question is OpenTransport issue 67, the async policy is Dart issue 62), so
  Dart does not meet that sentence of OT-SES-227 and the blocking-hook sentence of OT-SES-261: the session is held until
  the call returns, then its answer is discarded because the deadline passed, and the session closes `internal-error`.
  The conformance gate classifies `handshake-validation-deadline-expires`, `handshake-validation-deadline-is-the-handshake-budget`,
  `handshake-validation-throw-closes`, `refresh-validation-deadline-expires` and `refresh-validation-refusal-keeps-session`
  in slice with driven tests on both transports, and names every unclassified id at once.
- `SessionClient.refreshAuthentication()` throws `SessionCancelled` when the session has ended or ends before
  `REFRESHED`; it used to wait forever when the server closed the session.
- Session options carry the WebTransport idle timeout and keep-alive interval of OT-SES-021
  (`idleTimeout` default 30 s, floor 30 s, ceiling 1 h; `keepAliveInterval` default and maximum
  10 s, minimum 1 s). Values outside those bounds are refused before serving or connecting, with no
  silent cap. This slice has no transport binding; the values are for the native binding to apply.
- `Int128.fromParts` and `Uint128.fromParts` are const constructors so a generated DTO constructor default can name
  them (OT-CAT-110). Readers and writers still refuse to start under dart2js.
- Session layer of `spec/session.md` as `package:open_transport/session.dart` (serialization stays in
  `open_transport.dart`, design lock D10): frame codec (1-byte type, shortest QUIC varint length, bounded payload),
  `HELLO` / `AUTHENTICATE` / `AUTHENTICATED` / `REFRESH` / `REFRESHED` / `DRAIN` / `OPEN` / `PROBLEM`, connect checks
  (OT-SES-001, 005, 010, 012, 013), client refresh schedule of OT-SES-258 on an injectable clock, and a
  `CredentialValidator` the library never parses. Record hubs, anonymous sessions and the native binding are later
  slices. Vectors: `session.json` (81 cases).
- A uuid is the `UuidValue` of `package:uuid` (OpenTransport design lock D20): `readUuid` returns it and `writeUuid`
  takes it, and `WireUuid` and the `open_transport_uuid_value` package are gone. The reader accepts the ext `0x11` and the
  canonical lowercase text only; the writer writes the canonical lowercase text from the 128 bits however the value was
  built (a value whose text is no uuid is `non-canonical-text`, and `writeUuid` returns the `WireReason` now). A map may
  have uuid keys (OT-WIRE-513): `MessagePackReader.readMapUuidKey`, `JsonReader.readMapUuidKey`,
  `MessagePackWriter.writeMapUuidKey` and `JsonWriter.writeMapUuidKey` judge the key as a uuid, then its order by the 16
  bytes (sort a `Map<UuidValue, V>` with `MapKeyOrder.compareUuid`, never by the text a `UuidValue` was built with). The
  uuid writers are `@useResult`. The package depends on `package:uuid` and `package:meta`.
- Objects, unions and `json` values on MessagePack (OpenTransport design lock D19): `MessagePackReader.beginObject`,
  `readUnionStart` and `readJsonValue`, `MessagePackWriter.writeUnionStart` and `writeJsonValue`. An object is an array of one
  item per member in position order, a union is `[case rank, members...]`, a `json` tree is a MessagePack value tree. Both
  `readJsonValue` readers now refuse a whole binary64 of 2^63 or more (`range`), as the writers do (OT-WIRE-001, OT-WIRE-542).
- `JsonWriter.writeJsonValue` refuses a whole number of magnitude 2^63 or more with `range` (OT-WIRE-542), and
  `JsonReader.readUnionStart` gives `wrong-type` or `null-not-allowed` for a `$type` that is not a string (OT-WIRE-531).
- Objects, unions and `json` values on JSON: `JsonReader.beginObject`, `readMemberName`, `endObject`, `readUnionStart`,
  `readJsonValue` and `refuse`, `JsonWriter.writeMemberName`, `writeUnionStart` and `writeJsonValue`, and the immutable
  `JsonValue` tree.
- Strings (strict UTF-8), bytes, uuids, dates, times, datetimes, lists, maps and nullables on both wires, with
  `JsonReader`, `JsonWriter` (replacing `JsonNumberWriter`), `LocalDate`, `LocalTime`, `OffsetDateTime`, `WireUuid`,
  `MapKeyOrder` and `WireEnums`.
- Decimals compare and hash by value; `sameDatum` is the identity of the bits.
- The strict numeric core: IEEE 754 integers, binary floats and decimals, exact `Decimal128`
  arithmetic, and the strict MessagePack and JSON number readers and writers.
