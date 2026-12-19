# The Dart generator: types, codecs and typed session clients

Status: describes the generator as built (types and codecs of slice S5, typed session clients of S5e and their later
fixes). Open questions are `S5-Qn` in `docs/design/open-points.md` of the repository, each with a recommended default
that is built in.

## What it does

`open_transport_generator` reads one OpenTransport catalog (`OpenTransport` `spec/catalog.md`, format 1.0) and writes Dart
source: for every type entry an immutable DTO, enum, flags type or union, and the strict codecs for it on both wires. The
codecs call the strict readers and writers of `package:open_transport` (`JsonReader`, `JsonWriter`, `MessagePackReader`,
`MessagePackWriter`) and nothing else. The generator decides no wire form: the forms are fixed by `spec/protocol.md`
section 4 and `spec/slots.json`; the generator only chooses which runtime call each member takes and in which order
(OT-WIRE-523). There is no option, naming policy, resolver, switch or annotation that can change a wire form (design lock
D1; `OpenTransport` D10, D13, D16), no reflection and no `dart:mirrors`.

Phase 1 wrote types and codecs. This slice (S5e) emits typed session clients from the catalog's `services` over
`package:open_transport/session.dart`. REST-only operations are omitted. The WebTransport binding is a later slice;
generated clients depend only on the abstract session API. The config format is unchanged.

## Input and what is checked

The input is a catalog JSON file. The reader is the generator's own:

1. **A lossless JSON parser** (`lossless_json.dart`). Dart's `jsonDecode` turns an integer above 2^63 - 1 into a `double`
   and the catalog holds such values (`Mask64` of `rich.catalog.json`), so the catalog is parsed by a small strict parser
   that keeps every integer as a `BigInt`, refuses a repeated key, a fraction, an exponent, `-0` and text that is not JSON
   (`schema`, `catalog.md` section 1; required test values 9007199254740992 and 9007199254740993, `Mask64.high` and
   `Mask64.all`).
2. **The structure the generator consumes** (`catalog_reader.dart`): the exact keys of the document, the types and
   every member, case and enum value, the type-expression grammar of section 5, and every rule whose violation would make
   the generated code wrong or the generation loop forever: names (OT-CAT-010), orders and positions (OT-CAT-020), parents
   and cycles (OT-CAT-021), generic arity and regular recursion with the instantiation limit (OT-CAT-022; a template's own
   body is closed with its parameters bare, so a template whose closure overflows is refused though nothing uses it, and
   the member visits of all closings of a catalog share one budget of 100,000, a number the reference checker's work
   cap also has, counted in another unit, and 8 MiB of characters of the member types that closings build; a member whose closed expression would exceed the parts limit or 16 KiB of text is refused before it is built, counted on its structure), finite values (OT-CAT-023: `uninhabitable-type`, judged only on a catalog that has no `non-regular-generic` and
   whose closing has hit no limit: the reference reports it next to those, the generator does not), enums
   (OT-CAT-030), union tags and cases (OT-CAT-040), type expressions (OT-CAT-050, 051, 052), reserved names (OT-CAT-091,
   092). A finding is `{code, path, message}`: a code of `catalog.md` section 12 and the JSON pointer of the faulty
   element. Findings are sorted by path, then code (the order of `conformance/catalog/refusals.json`), all are printed, and
   the exit code is non-zero.
3. **What it does not check**: the rules that only a merge or a drift guard needs.
   `CatalogCheck` (`tools/CatalogCheck` of the spec repository) is the conformance validator of the catalog format; the
   generator is not a second one. The tests run `CatalogCheck` on every fixture catalog they generate from (a documented
   step, below), and run the generator's reader against every refusal case of `refusals.json` that falls within its
   checks, asserting the same codes at the same pointers. The generator does check OT-CAT-060 to 080 (services, hubs,
   operations, records, mounts), OT-CAT-110 (`client-default-ineligible`, `client-default-not-constant`,
   `client-default-missing`, `client-default-kind`, `client-default-range`, `client-default-undeclared`, and
   `invalid-text` on a string `clientDefault`), OT-CAT-111 (`client-default-on-read`, `client-default-not-request`)
   and OT-CAT-120 and 121 (unified `security.roles`: `null` on an operation is anonymous, `[]` is deny-all, a non-empty
   list is any-of; a legacy `anonymous` key is `schema`; `anonymous-on-push` and `anonymous-on-record` at
   `<operation>/security/roles`) by walking services. The marker changes no signature: the doc comment of a generated
   method says that a session opened with no token may call the operation, and the client refuses nothing itself (the
   server answers 401, OT-SES-316).

Dart-specific refusals use the codes the catalog has. A wire member name or enum member name (first letter lowered) that is a
reserved word of Dart, and the type name `Function`, are `reserved-word` (OT-CAT-093); the generator also refuses the lower-case
core type names `int`, `double`, `num`, `bool` and `dynamic` as member names under the same code, because `final int int;` does not
compile and OT-CAT-093 does not list them (a spec gap, S5-Q1). A type named like the runtime, `dart_mappable` or the list of OT-CAT-091
is `reserved-type-name`; a type whose generated names (`<Name>Codec`, `<Name>Mapper`, `<Name>Mappable`, `<Name>CopyWith`,
`<Name>ValueCopy`, or its file) would collide with another type's is `generated-name-collision` (S5-Q7). The generator never
renames, and a reserved word that nevertheless reached the emitter would be a defect of the reader, not something the
emitter escapes.

## Output layout

One command writes into one output folder (default `lib/src/generated`):

| File | Holds |
| --- | --- |
| `<snake_name>.dart` | one catalog type: its Dart type and its codec class |
| `<snake_union>.dart` | a union, **every type that has the union in its parent chain** (its cases and abstract intermediates), and their codec classes: a `sealed` class and its subtypes must live in one library (S5-Q8) |
| `<snake_name>.mapper.dart` | written by `build_runner` (`dart_mappable_builder`), not by the generator |
| `<library>.dart` | the barrel: `export`s every generated file; `<library>` is the `library` of the config |

Every generated file starts with a header that says it is generated, from which catalog (title, API version, format) and
that it must not be edited. There is no timestamp and no generator version in a file, so a second run changes nothing. The
generator deletes a file of its own earlier output that the catalog no longer produces (recognised by the header), and
nothing else. Source text is built with `StringBuffer`s in a fixed layout and formatted in process with `dart_style`, so the
output equals what `dart format` writes (a test runs `dart format --set-exit-if-changed` on it) and the library function returns
final text.

## The generated Dart types

| Catalog | Dart |
| --- | --- |
| `object` | `final class` (`abstract class` when `abstract`), `@MappableClass`, `final` fields, constructor with `required` named parameters for every member including the nullable ones, except a member with `clientDefault` (OT-CAT-110) whose parameter is named and has that constant as its default; `const` when no member needs a copy |
| `object` with `parameters` | a generic class `Page<T>` |
| `object` with `parent` | `extends` the parent (the closed parent for a generic one: `extends Envelope<String>`); `required super.x` for the parent's members, `super.x = <literal>` for an inherited member with a `clientDefault` |
| `union` | `sealed class`; its `members` are the fields of the base; each case is a `final class` that extends it (in the same file) |
| `enum` | `enum`, constants named as the members (first letter lowered); the integer of each constant lives in the codec |
| `enum` with `flags` | an extension type over `int` (the `flags` row of `slots.json`): the named constants, `none`, `all`, `fromBits` (the one way to build from an integer), `bits`, `isEmpty`, `isNotEmpty`, `contains`, `containsAny`, `values`, `describe()`, and the operators `\|`, `&`, `^`, `-` (`without`), `~` within the declared mask |
| `uuid` | `UuidValue` of `package:uuid`, everywhere: member, list element, map key and value, type argument, nullable |
| the other kinds | the `dart` column of `slots.json` (`Float16`, `Uint64`, `Decimal128`, `OffsetDateTime`, `Uint8List`, `JsonValue`, ...) |
| `list<T>`, `map<V>`, `map<uuid,V>`, `nullable<T>` | `List<T>`, `Map<String, V>`, `Map<UuidValue, V>`, `T?` |

Immutability (OT-WIRE-408, D21): no non-final field, no public setter. A collection member is held unmodifiable: a
constructor with such a member is not `const` and copies it into `List.unmodifiable`, `Map.unmodifiable` or, for `bytes`, an
unmodifiable view of a copy (`asUnmodifiableView`). A collection of collections is copied by one generated private function
per distinct collection type expression (`_freeze3(v)` calls `_freeze2`), so nested collections are frozen all the way down
and the text grows with the depth, not with its square. A `json` member is a `JsonValue`, already immutable. A closed generic
use takes no list, map or bytes as a type argument (`generic-argument-is-collection`, a rule of the catalog), so a value of a
type parameter is a scalar or a DTO, and a DTO freezes its own collections: a generic class never has to reach into a
type argument.
A constructor parameter is `required` unless the member has a `clientDefault` (OT-CAT-110): then it is named and has that
constant as its default. The default is a Dart-side convenience only: the writer still writes the member and the reader still
requires it (OT-WIRE-552). Every `required` parameter comes before every defaulted one, each group in wire order.

A member type of more than 80 characters that mentions no type parameter is named by a public alias `<Type><Member>` over a
chain of private aliases (S5-Q14), so the field, the constructor and the copy do not repeat the text, and a class with more
than 8,192 characters of type text, or a catalog with more than 1 MiB of it, is refused (`class-too-complex`,
`catalog-too-complex`) before anything is written; the emitter counts its output and stops at 8 MiB (`output-too-large`).

`dart_mappable` is used for exactly what the requirements list: `@MappableClass(generateMethods: GenerateMethods.copy |
GenerateMethods.equals | GenerateMethods.stringify)` generates `copyWith`, `==`, `hashCode` and `toString` through the
mixin `<Name>Mappable` of the `.mapper.dart` part. The `decode` and `encode` flags are never set, so no `toMap`, `fromMap`,
`toJson`, `fromJson` or `fromJsonString` is generated. The builder still emits a public mapper per class that could encode
and decode it in `dart_mappable`'s own form, a second wire form and a reader that accepts what the strict reader refuses, so
every class carries `hook: SerializationRefused()` and every field `@MappableField(hook: SerializationRefused())`: a generated
`MappingHook` (file `serialization_refused.dart`) whose `beforeEncode` and `beforeDecode` throw `UnsupportedError`. The hook is
called on the encode and decode paths only (spikes, S5-Q6: every `encodeJson`, `encodeMap`, `decodeJson`, `decodeMap`,
`encodeValue`, `decodeValue`, every `MapperContainer.globals` route, and, through the field hooks, `instantiate(DecodingData)`,
`Field.encode` and `Field.decode` throw for plain, inherited, sealed, abstract and generic classes and for a class that extends a
closed generic, while `copyWith`, `==`, `hashCode` and `toString` work), so the wire is the strict codecs and nothing else. Enums and flags do not use `dart_mappable`
(they already have value equality).

## The codecs

Per concrete type (and per closed use of a template) one `abstract final class <Name>Codec` with four static functions
and the constants they need:

```dart
abstract final class Flat5Codec {
  static const List<String> _names = ['alpha', 'beta', 'delta', 'epsilon', 'gamma'];

  static WireReason writeJson(JsonWriter w, Flat5 value) { ... }
  static Flat5? readJson(JsonReader r) { ... }
  static WireReason writeMessagePack(MessagePackWriter w, Flat5 value) { ... }
  static Flat5? readMessagePack(MessagePackReader r) { ... }
}
```

The shape is the one of `packages/open_transport/test/support/hand_written.dart` (written in S4c to prove the primitives
are enough) and of `api-shape.md`: a write returns the first `WireReason`, a read returns the value or null with the
reason on the reader, refusals are values and never exceptions.

- **Object.** Members are taken in position order (the catalog's `position`, validated to be 0 to N - 1 over the chain).
  JSON: `writeObjectStart`, then per member `writeMemberName` and the value, then `writeObjectEnd`; the reader calls
  `beginObject`, `readMemberName(names, i)` per member and `endObject(names)`. MessagePack: `writeArrayHeader(N)`, the
  members, `endContainer()`; the reader calls `beginObject(N)`, the members, `endContainer()`. Member values use the
  runtime call of the kind (`writeInt32`, `readDecimal128`, ...) from a table in `wire_calls.dart` that is checked against
  the runtime's public methods by a test.
- **Null.** A `nullable` member is `writeNull()` or the inner write, and `consumeNull()` then the inner read. A
  non-nullable member is a non-nullable Dart type, so `null-not-allowed` on write cannot occur and the reader refuses a
  `null` in a non-nullable slot through the member's own reader.
- **Union.** The codec of the union switches on the sealed type (an exhaustive `switch`, no type tests by name, no
  reflection). JSON: `writeUnionStart(caseId)`, the case's members, `writeObjectEnd`; reader: `readUnionStart(caseIds)`
  gives the index, then the members of that case. MessagePack: `writeUnionStart(tag, memberCount)`, the members,
  `endContainer()`; reader `readUnionStart(memberCounts)`. The case ids, tags and member counts are constants in the
  codec; the tag is the catalog's `tag` (the rank of the id by UTF-8 bytes, validated). The members of a case are the
  members of its whole parent chain (the union's own first).
- **Generics.** A template is one generic Dart class, and its codec is emitted **per distinct closed use** that the
  catalog contains (found by closing every member type, `Page<int32>`, `Page<list<uuid>>`, `Pair<string,nullable<int32>>`),
  named `<Name>Of<Args>Codec` (`PageOfInt32Codec`, `PageOfListUuidCodec`), the shape of the .NET generator
  (monomorphised codecs, nothing generic at run time). Closing stops after 512 closed uses or an expression of 1,024 parts
  (`generic-instantiation-limit`). A closed use is written as the object it denotes (OT-WIRE-522); positions never depend on
  an argument.
- **Collections.** Each distinct container expression used by a member gets one private function per wire and direction in
  the file that uses it (`_writeJson3`, `_readMessagePack3`, ...), with a doc comment naming the expression, so a
  member of 64 nested lists is 64 small functions and not 64 nested blocks. A list is `writeArrayStart`/items/`writeArrayEnd`
  (JSON) or `writeArrayHeader(n)`/items/`endContainer()`; the reader grows its list as items are read and never sizes it
  from a header's claim (OT-WIRE-601). A map is written in the order of the keys' bytes: the writer sorts the entries with
  `MapKeyOrder.compare` (string keys) or `MapKeyOrder.compareUuid` (uuid keys, the 16 bytes) and uses `writeMapKey` or
  `writeMapUuidKey`; the reader uses `readMapKey` or `readMapUuidKey`, which refuse an unsorted or repeated key.
- **Enums and flags.** An enum is its integer in the form of `underlying`: the codec holds a `switch` from constant to
  integer and from integer to constant; an undeclared integer is `r.refuse(WireReason.undeclaredEnum)`. A flags value is
  the integer with the declared mask: `WireEnums.checkFlags` on write and read (`flags-mask`). A `uint64` underlying kind
  passes its bit pattern (`Uint64.bits`), written as a hexadecimal literal where it is 2^63 or more.
- **`json`.** `readJsonValue()` and `writeJsonValue(tree)` on both wires.
- **Depth.** Every list, map, object and union opens one level in the runtime, which refuses the 65th (OT-WIRE-600); the
  generated code adds no depth of its own and no recursion beyond the type's own nesting.

Reading builds the immutable value through its constructor, which freezes the collections it was given, for a plain class, a
generic class, a case of a union and a class that extends a closed generic alike: the constructor of the class that declares a
member freezes it, and a class that extends passes its inherited members up (`super.x`). The reader adds no copy of its own.

## Naming

Derived from the catalog only (`catalog.md` section 10): a DTO, enum or union is the entry's `name`; a member is its wire
name with the first letter in Dart case (it is already lower case); a file is the snake case of the type name; a codec is
`<Name>Codec`. A catalog that makes two derived names equal (two files, two codec names, a type named `Flat5Codec` beside
`Flat5`, a name that the mapper builder declares, `<Name>Mapper`, `<Name>Mappable`, `<Name>CopyWith`) is refused as
`generated-name-collision`; the generator never renames, aliases or numbers. The reader finds the collisions that depend on type
names alone; the emitter finds the rest (two closed uses of one template whose codec names are equal, such as `Page<ListNote>`
and `Page<list<Note>>`, a type named like the codec of a closed use, a type whose file is the barrel named by `library`) and
refuses them with the same code.

## Config and CLI

`dart run open_transport_generator:generate --config open_transport.yaml` (default config path `open_transport.yaml` in the
current folder). One command per app, like `swagger_parser`:

```yaml
catalog: openapi/catalog.json     # the catalog, relative to this file
output: lib/src/generated         # the output folder, relative to this file
library: api                      # barrel name, default: the name of the output folder
build_runner: true                # run build_runner for dart_mappable after generating (default true)
```

The closed uses that no member or parent names are the catalog's own `closedUses` (OT-CAT-004), not a config key.

Only layout and tooling keys exist; the config has **no wire option** and an unknown key is an error (`unknown key`, with
the file and the key). The CLI prints what it wrote, exits 0 on success, 64 for a usage or config error and 1 when the
catalog is refused (the findings, one per line: `code path message`) or a step fails; a failing step's output is shown
unchanged. The `--check` flag generates in memory and fails when the output on disk differs, byte for byte (a CI drift guard; the generator writes LF only, so the output folder is checked out with LF). `build_runner` runs as `dart run build_runner build --delete-conflicting-outputs` with an argument array and no shell, through the `dart` executable that runs the generator (an AOT build of the generator is refused for it). The library
API (`generateCatalog`) takes the parsed catalog and the config and returns the file contents as a map from relative path
to text: that is what the golden tests assert and what the CLI writes.

## Typed session clients

- The catalog reader builds `services` through the same rules as CatalogCheck (`service_rules.dart`). Closed uses that
  operations name are extra roots of `_closeGenerics`; no config key is added.
- `client_emitter.dart` writes one file per service and hub client, plus `{library}_problem.dart`. Codecs are
  `PageOfInt32Codec.writeJson(w, page)` over the session codec kind. The generated code imports
  `package:open_transport/session.dart` and does not bind QUIC or WebTransport.
- REST-only operations are omitted. A hub operation that lists the session pair only (OT-CAT-061: a `unary`,
  `server-stream` or `client-stream` of a hub may omit `rest`) is emitted like any session operation: the emitter keys on
  the session transports, not on `rest`. Record `Open` uses `NullSlotValue` / `UuidSlotValue`. Empty `OPEN` parameter lists
  are `const Open(path, [])`.
- **Path kinds.** A path parameter takes the slot of its kind (OT-CAT-062): `int8` to `int64`, `int128`, `uint8` to
  `uint64`, `uint128`, `boolean`, `string`, `uuid`, `date`, `time` and `datetime`, each as its own `*SlotValue`; an enum is
  its integer in the slot of its `underlying` kind (a `uint64` value above the int64 range as its bits); a flags type is the
  integer of its bits in the slot of its underlying kind. Any other kind is refused by the catalog check before the emitter
  runs.
- **Generated classes.** `<Service>Client` and `<Hub>HubClient` with one method per session operation, in composed-path
  then name order, so the output does not depend on the catalog's order; `<Op>Call` per duplex operation (`send`,
  `replies`, `close`); `<Record>Handle` for the `Open` of a record hub (the first snapshot, `changes`, `edit`, `dispose`);
  `<Hub>HubChannel` with the sealed `<Hub>HubPush` and one case per push, only for a hub that has a push (a hub without a
  push does not grow `openClientChannel`); and `<Library>Problem`, the typed problem every call throws for a `PROBLEM`.
  An `Open` of a hub without a record is an ordinary duplex operation with its own `OpenCall`.
- **Frames.** A unary, server-stream or client-stream call, and the `close()` of a duplex call, write `END` and finish
  the client direction right after it (OT-SES-330). One reader owns each stream: a record handle's `changes` and `edit`
  share the stream, `edit` only writes, and the reader runs only while `changes` has a listener that is not paused
  (OT-SES-351). `dispose` resets `cancel` (OT-SES-705).
- **Names and docs.** An operation named `Session`, or `OpenClientChannel` on a hub with a push, would collide with a
  member of the client and is refused as `generated-name-collision`; a name that is only a local of the emitted method
  (`Stream`, `Request`, `Frame`, `Channel`) is allowed. Operation summaries and descriptions go through `docEscape`, so
  catalog text is never a Dartdoc reference, HTML or directive.

## Existing types (`types_library`)

An application that keeps its DTOs in a package of its own gets the codecs and clients without a second copy of every type.
The config key `types_library` (a package URI) is the generator's own, like `output`: it changes which files are written and
nothing on the wire (design lock D1, D10), and it is not an option of the codec packages. It is the Dart column of
`opentransport-gen --types-namespace` (OpenTransport.NET#112). The README has the config, a worked example and the class
shape; the reasons are here.

- **The codecs are generated, not implemented by the class.** The codec of a type is a static function over the readers and
  writers that names the class's members and constructor (`value.label`, `AccountConnect(kind: m0, label: m1)`); nothing in it
  needs the class to carry a mapper, a mixin or an interface. The files stay in the output folder (one per type, the same names
  as in the default mode), each importing the names it uses with `show`. So the answer to who provides the strict calls is: the
  generator, into the application's own output folder, as it does for its own types. A public runtime interface in
  `open_transport`, or a mapper contract, would be a second place a wire form could live (design lock D8, S5-Q6), and none is
  added.
- **No second wire form.** `dart_mappable` is not involved (no `@MappableClass`, no part file, no `SerializationRefused`, no
  `build_runner`), and the key refuses `build_runner: true` beside it. A reader refuses every form but the specified one because
  it is the same reader.
- **The analyzer is the check.** Everything the codecs and clients name is resolved against the library, so a missing type,
  member, constructor parameter, enum value or union case, a member of another type, a `switch` over an enum with an extra value
  and a case that is not a subtype of its union fail `dart analyze`. What a compiler cannot say (an extra member, member order,
  a `dynamic` member without `strict-casts`, client defaults, immutability) is listed in the README as not checked; the Dart
  tool has no catalog writer, so the catalog is the contract.
- **Names.** One library, each type a top-level name of it, spelled as in the catalog. A map from names to libraries is not
  built; an application with several libraries exports them from one.
- **Flags need two public members** (issue 61). The codec of a flags type read and wrote the private constructor and field of
  its extension type, which a codec in another library cannot reach, and the public constants do not give every valid
  value (a declared member may be several bits, OT-CAT-030, and a combination of declared bits is valid whether or not a
  member has that value, OT-WIRE-501). Both modes now use one text for the codec: `value.bits` to write, and
  `T.fromBits(int)` to build after `WireEnums.checkFlags(raw, _declared)` has judged the integer, so the wire rule (the mask,
  the reason `flags-mask`, the order after the range of the kind) stays in the codec, from the catalog, and a hand-written
  class cannot change it for a value that comes from the wire. The writer reads `bits` once, so the integer it judges is the one
  it writes. What the class does inside `fromBits` is the application's: a mask of the class that is narrower than the catalog's
  throws out of the reader (README, "What is checked, and what is not"). The entry is a `factory` constructor or a `static` method (the fixtures have one of each): the call `T.fromBits(raw)` is the same, and
  no interface is added to `open_transport` (an interface would be one more public name for the same two members and could not
  be checked more strictly than the call is). The generated entry throws a `WireException` with `flags-mask` for a bit outside
  the mask, so the invariant of the type (no undeclared bit) holds for a direct caller too; the check repeats the one the
  codec made, and it is the entry's own rule, not a second wire form. A flags class without the entry, without `bits`, or with
  an entry that takes another type fails `dart analyze` (three tests).
  A `uint64` kind passes its 64-bit pattern as an `int` (negative from bit 63) on the VM and on dart2wasm; dart2js stays unsupported.
  A flags member called `fromBits` is a `reserved-member-name`: it would be the entry's name.
- **Spec.** No catalog, wire, vector or scenario change.

## Proof (what the tests do)

1. Generator unit tests: golden generated source for small catalogs, every refusal path (the `refusals.json` cases within
   the generator's checks, the lossless integer values, Dart reserved words, derived-name collisions), determinism (a second
   run is byte-identical), and the guard tests of `generator-requirements.md`: no `String`-typed uuid anywhere in the output
   (member, parameter, list element, map key or value, closed generic argument, nullable), no non-final field, no mutable
   collection type, no `toMap`/`fromMap`/`toJson`/`fromJson`, `@MappableClass` limited to copy, equals and stringify.
2. The generated codecs of `objects.catalog.json` run all 192 cases of `objects.json` on both wires, on the Dart VM and on
   dart2wasm in Chrome, with the same counts, through the vector runner of `open_transport`'s test support, and agree with its
   catalog-driven interpreter (the oracle): the same bytes for a golden, the same reason for a refusal, on the vectors and on
   10,000 random mutations of the goldens. Two write refusals (an undeclared enum value, a null in a non-nullable member) cannot
   be built as a generated value; the interpreter's refusal reason stands for them and a test pins the two. The generated code of
   `rich.catalog.json` round-trips values of every kind, collection, closed generic and union it holds, and a value of it cannot
   be changed through any route.
3. The runtime's `ensureExactIntegers` guard is unchanged (dart2js is unsupported for 1.0; two Chrome tests check the guard); `dart format` and `dart analyze --fatal-infos` are clean on the
   generator, its tests and the committed generated fixtures.
4. The CLI end to end: a temporary app inside the worktree with a config and a catalog, the CLI as a process, `build_runner`, the
   generated code compiled, analysed with the repository's rules and used by a program, and a second run that changes nothing,
   compared byte for byte.
5. `CatalogCheck` runs on every fixture catalog used (documented step below).
6. Existing types: `generator_existing_types_test.dart` (the config key, the files, no type declaration, the golden
   `test/fixtures/out/existing_types`, the flags codec text, the CLI), `generated_existing_types_test.dart` (a duplex call of a
   six-case union and a unary call over the in-memory session in both session codecs against the hand-written package
   `test/fixtures/existing_contracts`, the strict readers on other wire forms, and two hand-written flags types, an `int32` one
   with a member of two bits and a `uint64` one with bit 63: every combination, the unknown bits, the text and fraction forms,
   and a unary call with a flags path parameter) and `generator_existing_types_analyze_test.dart` (each mismatch, a flags class
   without `fromBits` or `bits` included, fails `dart analyze`; the output against the types the default mode wrote analyses
   clean).

### Running `CatalogCheck` on the fixtures

`tools/CatalogCheck` is a .NET tool of the spec repository: `dotnet run --project tools/CatalogCheck -- file <catalog.json>`
exits 0 for a valid catalog. The test `catalog_check_test.dart` runs it on `objects.catalog.json`, `rich.catalog.json`,
`minimal.catalog.json` and the mini catalog of the unit tests, the golden files and the CLI tests, from a `git archive` of the spec
checkout built under the worktree's git-ignored `.scratch` folder (never in the spec checkout), and fails when `dotnet` or the tool
is missing. The reader's own test runs the 192 refusal cases of `refusals.json` and requires, for the 119 that fall within the
generator's checks, exactly the expected codes at exactly the expected pointers.
