# Glossary

- **Slot**: one kind of value on the wire (an integer width, a float, a decimal, a string, an object).
  The slot table is `OpenTransport` `spec/slots.json`.
- **Strict reader**: a reader that accepts exactly one form per slot and refuses everything else with
  a named reason (`WireReason`).
- **Vector**: a golden example (bytes and value) or a refusal (bytes and reason) from the shared spec.
- **Pending-owner**: a vector or rule marked as waiting for the owner's answer; the runner reports it
  and does not fail on it. No vector carries the mark since the MessagePack object layout was approved
  (design lock D6).
- **Position**: the 0-based rank of an object member under the member order of `OpenTransport` OT-WIRE-523
  (inheritance level, then members with an explicit order, then the rest by name bytes). A MessagePack object
  is an array whose item `i` is the member at position `i`.
- **Case tag**: the rank of a union case id among the union's case ids by UTF-8 bytes; the first item of a
  MessagePack union array, followed by the members of the case.
- **Datum**: a decimal as a sign, a coefficient and an exponent. Two data of equal value and different
  exponents (`1.50` and `1.5`) are one cohort and two data; both survive a round trip.
- **BID**: binary integer decimal, the encoding of the IEEE 754 decimal formats that the wire uses,
  big-endian.
- **Wrapper type**: a Dart value type over the raw IEEE bits of a kind that Dart has no native type for
  (`Float16`, `Decimal128`, `Int128`, ...).
- **Exact integers**: a platform whose `int` is a signed 64-bit integer (the VM and dart2wasm; dart2js is
  unsupported for 1.0); `ensureExactIntegers()` checks it.
