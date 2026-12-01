# Glossary

- **Slot**: one kind of value on the wire (an integer width, a float, a decimal, a string, an object).
  The slot table is `OpenTransport` `spec/slots.json`.
- **Strict reader**: a reader that accepts exactly one form per slot and refuses everything else with
  a named reason (`WireReason`).
- **Vector**: a golden example (bytes and value) or a refusal (bytes and reason) from the shared spec.
- **Pending-owner**: a vector or rule marked as waiting for the owner's answer; the runner reports it
  and does not fail on it.
- **Datum**: a decimal as a sign, a coefficient and an exponent. Two data of equal value and different
  exponents (`1.50` and `1.5`) are one cohort and two data; both survive a round trip.
- **BID**: binary integer decimal, the encoding of the IEEE 754 decimal formats that the wire uses,
  big-endian.
- **Wrapper type**: a Dart value type over the raw IEEE bits of a kind that Dart has no native type for
  (`Float16`, `Decimal128`, `Int128`, ...).
- **Exact integers**: a platform whose `int` is a signed 64-bit integer (the VM and dart2wasm, not
  dart2js); `ensureExactIntegers()` checks it.
