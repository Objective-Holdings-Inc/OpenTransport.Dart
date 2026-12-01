# Open points of slice S4a

Each point is a place where `OpenTransport` (the spec text, `slots.json`, the vectors or the data-type design) does
not decide, disagrees with itself, or where this implementation had to choose. The spec repository was not edited.
Every choice below is built in and covered by a test unless it says otherwise.

## Findings in the spec repository

### S4a-1. `vectors/README.md` case counts are stale

`vectors/README.md` (table "Files") says `ieee.json` has 265 cases and `wire.json` 138. The files hold 486 and 152
(`manifest.json` plans 486 and 152; the runner checks every file against the manifest). `manifest.json` has
`numericTarget` 960, and the four numeric files hold 947 cases (486 + 180 + 167 + 114).

### S4a-2. Vectors that name a .NET-only type

`decimal-arith.json` has 12 `convert` cases whose target or source is `fixed96`, the shape of `System.Decimal`
(a 96-bit coefficient with a scale of 0 to 28). Dart has no such type. The runner applies the rule of the vector
format to the datum (exact keep, `range` unless the exponent is -28 to 0 and the coefficient is below 2^96) in the
runner itself, not in the library. **Question:** should a language without a `fixed96` type mark these cases
out-of-scope? They run and pass here, but they test the runner's predicate, not a library type.

### S4a-3. `checkedAgainst` has no `dart-native` or `dart-wasm` yet

`vectors/README.md` allows the entries `dart-native` and `dart-wasm`; the files do not list them. The Dart runner now
passes every case of the four numeric files on both. The spec repository can add the entries.

### S4a-4. Slot-table notes versus the data-type matrix

`slots.json` says `Uint64` is an "extension type over int bits" and `Float32` a "wrapper over double with the fround
invariant"; `data-type-matrix.md` section 4 says `fromBits` validates and `==` of a decimal is by value (as C#).
Four of those are not followed, with reasons:

- **Value classes, not extension types.** An extension type cannot override `toString`, so `'$value'` would print the
  raw `int` of the bits, and `x is Decimal32` is true for every `int` at run time, which breaks any dispatch on type
  in the later object layers. `Uint64`, `Float16`, `Float32`, `Decimal32` and `Decimal64` are `final class` values
  with one `int` field. The cost is one small allocation per value read; `Decimal128`, `Float128`, `Int128` and
  `Uint128` hold two `int`s and allocate the same way.
- **`Float32` over its 32 bits, not over a `double`.** Equality by bits (negative zero is not positive zero) and a NaN
  that keeps its payload (a writer refuses it by name) need the bits. `toDouble()` is exact and
  `fromDoubleRounded` / `fromDoubleExact` are the named conversions in.
- **`fromBits` does not validate.** The `write-refuse` vectors hand the writer a decimal or float whose bits are NaN
  (`{"bits": "7c000000"}`); the wrapper must hold them for the writer to refuse them. Validation is at the wire
  (reader and writer) and in `fromDatum`.
- **`==` of a decimal is by datum, `compareTo` is by value.** The spec says a reader returns "the datum, exponent
  included" and cohort members "are distinct data"; an `==` that said `1.50 == 1.5` would let a test pass while a
  reader dropped the exponent. **Question:** does the owner want by-value `==` as in C#? It is a one-line change per
  type, but then the runner needs `isSameDatum`.

## Choices the spec leaves open (the same choices as the .NET implementation)

The numbering follows `OpenTransport.NET` `docs/design/open-points.md` (S1a-n) where the point is the same.

- **S1a-1, a syntax error is judged before the length bound** in a JSON number (`+11111` in an int8 slot is
  `syntax`, not `too-long`). No vector has both faults.
- **S1a-2, bytes after a JSON value are `syntax`**, never `trailing-bytes`; `JsonNumberReader` takes the exact bytes of
  one value and never trims whitespace (design lock D16).
- **S1a-3, empty input is `under-read`** on both wires.
- **S1a-4, an ext token in a slot that is not an ext slot is `wrong-type`**; in an ext slot, `fixext 1` and `ext 8`,
  `16`, `32` are `ext-mismatch`; `c1` is `syntax`; nil is `null-not-allowed` everywhere.
- **S1a-5, the code wins over the width**: the decimal128 code in a `fixext 8` is `ext-mismatch`, not `length`; the header
  is judged before the payload.
- **S1a-6, non-shortest is judged before range** (`d3 ff..ff` in a uint64 slot is `non-shortest`).
- **S1a-7, decimal arithmetic** clamps as IEEE does (zeros are added only to bring a too large exponent into range,
  digits are dropped only when they are zeros), a zero result is positive zero, `non-finite` wins over `range` when a
  result is above the largest value and too wide, and `round` accepts a negative digit count. No vector decides these;
  the property tests in `test/decimal_test.dart` pin them.
- **S1a-9, bits that are no datum are `range` on write**; NaN and the infinities are `non-finite`.
- **S1a-10, the float grammar is a filter and the equality with the writer's text decides.**

## Choices of this implementation

- **S4a-5, refusals are returned on the wire path and thrown by the helpers** (`api-shape.md`).
- **S4a-6, `ensureExactIntegers()` is called by every constructor of a reader, a writer and a 128-bit type**, because a
  library has no start-up hook. An application can call it from `main` to fail before any work. Verified by compiling
  with dart2js and running in Chrome (`test/dart2js_refusal_test.dart`).
- **S4a-7, one algorithm for every float width.** Text and rounding use exact big integers for binary16, 32, 64 and
  128 alike; the runtime's `double.parse` and `double.toString` are not on the wire path. The tests use
  `double.toString` as an independent oracle for binary64 digits only. A BigInt formatter is slow (about 1.3 us for a
  binary64 text); a platform fast path for binary64 can come later, with this code as the reference.
- **S4a-8, the JSON decimal and float readers allocate** (a `String` of the digits and of the canonical text). The
  decimal128 JSON parse of a money value takes about 0.4 us on the VM; the MessagePack paths allocate only the value.
- **S4a-9, the vector runner reads the spec from `OPENTRANSPORT_SPEC`, else the sibling `OpenTransport` folder searched
  upward**, so a worktree under `.worktrees` finds it; a missing spec fails naming every path tried. On dart2wasm a
  tool copies the spec files into the git-ignored `test/generated/spec` and the test fetches them from the test
  server.

## Gaps found while testing

- The shortest-form boundary vectors the .NET slice asked for (`cc 7f`, `cd 00 ff`, ...) are now in `ieee.json`; the
  Dart `integer_codec_test.dart` checks every format boundary for every width as well.
- `objects.json` holds 43 `pending-owner` cases (the MessagePack object and union layout, open point P15) and 54
  others; `wire.json` holds 152 cases. All 249 are counted as pending-owner or out-of-scope by the runner, none runs.
