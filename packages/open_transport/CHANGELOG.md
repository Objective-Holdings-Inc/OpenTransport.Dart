# Changelog

## 0.1.0

- Strings (strict UTF-8), bytes, uuids, dates, times, datetimes, lists, maps and nullables on both wires, with
  `JsonReader`, `JsonWriter` (replacing `JsonNumberWriter`), `LocalDate`, `LocalTime`, `OffsetDateTime`, `WireUuid`,
  `MapKeyOrder` and `WireEnums`.
- Decimals compare and hash by value; `sameDatum` is the identity of the bits.
- The strict numeric core: IEEE 754 integers, binary floats and decimals, exact `Decimal128`
  arithmetic, and the strict MessagePack and JSON number readers and writers.
