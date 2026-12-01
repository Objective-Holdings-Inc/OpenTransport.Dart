# Changelog

## 0.1.0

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
