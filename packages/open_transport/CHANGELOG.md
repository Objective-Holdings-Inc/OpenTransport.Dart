# Changelog

## 0.1.0

- Objects, unions and `json` values on JSON: `JsonReader.beginObject`, `readMemberName`, `endObject`, `readUnionStart`,
  `readJsonValue` and `refuse`, `JsonWriter.writeMemberName`, `writeUnionStart` and `writeJsonValue`, and the immutable
  `JsonValue` tree. The MessagePack layout of objects and unions is pending the owner and not built.
- Strings (strict UTF-8), bytes, uuids, dates, times, datetimes, lists, maps and nullables on both wires, with
  `JsonReader`, `JsonWriter` (replacing `JsonNumberWriter`), `LocalDate`, `LocalTime`, `OffsetDateTime`, `WireUuid`,
  `MapKeyOrder` and `WireEnums`.
- Decimals compare and hash by value; `sameDatum` is the identity of the bits.
- The strict numeric core: IEEE 754 integers, binary floats and decimals, exact `Decimal128`
  arithmetic, and the strict MessagePack and JSON number readers and writers.
