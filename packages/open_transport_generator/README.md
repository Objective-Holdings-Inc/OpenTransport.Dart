# open_transport_generator

Generates immutable Dart types, their strict [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport)
codecs, and typed session clients from a catalog: DTOs, enums, flags, unions, generics, lists, maps, nullables and `json`,
with the MessagePack and JSON readers and writers of `package:open_transport`, and one client class per service and hub over
`package:open_transport/session.dart`. One command per app, one config file, deterministic output.

REST-only operations are omitted from the session clients. The WebTransport binding is a later slice; generated clients
depend only on the abstract session API. A generated client wraps a connected `SessionClient`: it takes, builds and reads
no address, and the generated files carry no host, port or URL (the address is injected where the session is opened:
`BaseAddress` in `package:open_transport/session.dart`).

## One command per app

Add the packages the generated code uses, write a config file, run the command:

```yaml
# pubspec.yaml
dependencies:
  dart_mappable: ^4.11.0
  open_transport: ^0.2.0-beta.1 # the release of the generator (see pub.dev); a beta is chosen by naming it
  uuid: ^4.5.0

dev_dependencies:
  build_runner: ^2.16.0
  dart_mappable_builder: ^4.10.0
  open_transport_generator: ^0.2.0-beta.1 # the same release as open_transport
```

```yaml
# open_transport.yaml
catalog: openapi/catalog.json   # the catalog, relative to this file
output: lib/src/generated      # the output folder, relative to this file
library: api                   # the barrel file, api.dart; default: the name of the output folder
```

```text
dart run open_transport_generator:generate --config open_transport.yaml
```

Then `import 'package:my_app/src/generated/api.dart';`.

The command reads and checks the catalog, writes the Dart files, removes the files of an earlier run that the catalog no
longer produces, and runs `build_runner` (for the `copyWith`, equality and `toString` of `dart_mappable`). It exits 0 on success,
64 for a usage or config error, and 1 when the catalog is refused (every finding is printed as `code /json/pointer message`) or a
step fails. A second run changes nothing: no timestamp or version is written into a file.

### Config reference

| Key | Default | Meaning |
| --- | --- | --- |
| `catalog` | required | the catalog JSON file (`OpenTransport` `spec/catalog.md`, format 1.0) |
| `output` | `lib/src/generated` | the folder the generator owns |
| `library` | the output folder's name | the barrel file that exports every generated file |
| `build_runner` | `true` (`false` with `types_library`) | run `dart run build_runner build` in the project after generating; `false` prints the command instead; `true` with `types_library` is refused |
| `types_library` | none | the package URI of a library that already holds the catalog's types: write the codecs and clients against it and no type (see "Types that already exist") |

There is no wire option and there will not be one: the wire forms are fixed by the specification, and an unknown key in the
config is an error. The closed uses of generic templates (`Page<Note>`) that no member or parent names are the catalog's own
`closedUses` (`catalog.md` OT-CAT-004), not a config key. `--check` generates in memory and fails when the files on disk differ (a drift guard for CI).

## Types that already exist (`types_library`)

An application that keeps its DTOs in a package of its own (hand-written, or generated elsewhere) names that library, and
the generator writes the codecs and the typed clients against its classes: no type declaration, no `dart_mappable` mapper,
no `serialization_refused.dart`, no `build_runner` step. This is the Dart column of
`opentransport-gen --types-namespace` (OpenTransport.NET#112); the key is the generator's own, there is no option in the codec
packages and none for the wire (design lock D1, D10).

An application `acme_app` whose DTOs live in the package `acme_contracts` and that wants the generated hub client only:

```yaml
# acme_app/pubspec.yaml: no dart_mappable, no build_runner, no dart_mappable_builder
dependencies:
  acme_contracts: # the shared package that holds the DTOs
    path: ../acme_contracts
  open_transport: # not published yet: the same
    path: ../OpenTransport.Dart/packages/open_transport
  uuid: ^4.5.0 # when the catalog has a uuid

dev_dependencies:
  open_transport_generator: # not published yet: a path or git dependency on this repository
    path: ../OpenTransport.Dart/packages/open_transport_generator
```

```yaml
# acme_app/open_transport.yaml
catalog: catalog.json
output: lib/src/accounts
library: accounts
types_library: package:acme_contracts/acme_contracts.dart   # a package URI of a Dart library
```

```text
dart run open_transport_generator:generate --config open_transport.yaml
```

```dart
import 'package:acme_app/src/accounts/accounts.dart'; // the codecs and the clients
import 'package:acme_contracts/acme_contracts.dart'; // the types: the application's own

final hub = ConnectorsHubClient(session);              // over a handshaken SessionClient
final call = await hub.stream();                       // the duplex call of the catalog
await call.send(AccountConnect(kind: ConnectorKind.mail, label: 'work')); // acme_contracts classes
```

The generator writes one file per type that holds its `abstract final class <Name>Codec` (as before), the client files, the
problem class and the barrel. Each file imports the names of the library it uses with `show`
(`import 'package:acme_contracts/acme_contracts.dart' show AccountSummary;`), so a name the library exports that the file does
not use cannot clash with another import. The barrel exports the generated files only; the application imports the types from
its own library.

### What the codecs need from an existing class

Nothing is implemented and nothing is annotated: the codecs are the same plain functions over `JsonReader`, `JsonWriter`,
`MessagePackReader` and `MessagePackWriter` that the generator writes beside its own types, and they name your class's
members and constructor. There is no interface to implement, no mixin and no new runtime API; `dart_mappable` is not involved.
A constructor runs on well-formed input from the wire, so it should not throw: a constructor that does (a check of its own)
ends the stream with an error of the client instead of a refusal reason. A class that the catalog names must be:

| Catalog | The existing declaration |
| --- | --- |
| each type | a top-level declaration of `types_library` (or exported by it), named as in the catalog |
| `object` | a class with a public getter or field named as the wire member for every member of the whole parent chain, of exactly the Dart type of the table in "What is generated" (`UuidValue`, `UriValue`, `Decimal128`, `int`, `List<T>`, `Map<String, V>`, `T?`, ...), and an unnamed generative constructor with a named parameter of that name and type for every one of them (a parameter with a default is fine; a required one the catalog does not list is a compile error). A type with no member has a `const` constructor |
| `object` with `parameters` | a generic class with that many type parameters; the codec builds `Page<Note>(...)` of each closed use |
| `union` | a `sealed` class with every case of the catalog as a subtype, each case an `object` as above that lists the members of the union too |
| `enum` | a Dart `enum` with exactly one value per catalog member, named as the member with its first letter lower-cased (`Mail` is `mail`); its integer is in the codec, not in your enum |
| `enum` with `flags` | any type with the getter `int get bits` and the entry `T.fromBits(int)` that returns a `T` (an extension type over `int`, as the generator writes it, or a class of yours); see "Flags types" below |

### How the strict wire is kept

A wire form is one thing in one place: the codec. The reader of every kind (`readInt64`, `readUuid`, `readUri`,
`readDecimal128`, ...), every `WireReason`, the member order, the exact array length and the `null` rules are the code the
generator already writes and the vector run already proves, and they are the same text with or without existing types. What
changes is only the class the constructor and the getters belong to, so a stringified number, a second form of a uuid, a
member out of order, an enum by name or an undeclared enum value is refused with the same `WireReason`
(`generated_existing_types_test.dart` reads them through a hand-written class, and runs a duplex call and a unary call of
the hub over the in-memory session in both session codecs). Your class carries no `fromJson`, `toJson`
or mapper that the generated code calls, and the generator adds no lenient path: a class that does not fit does not compile.

### What is checked, and what is not

The generated files name every type, every member (with the exact type the catalog gives it, in both directions: the writer
assigns your member to the codec's parameter and the reader passes the decoded value to your constructor), every
constructor argument, every enum value (an exhaustive `switch`) and every case of a union, so `dart analyze` over the
generated folder is the check. These fail it (each is a test, `generator_existing_types_analyze_test.dart`):

- a type of the catalog that the library lacks (`undefined_shown_name`, `undefined_class`);
- a member that the class lacks (`undefined_getter`, `undefined_named_parameter`), or a required constructor parameter the
  catalog does not list (`missing_required_argument`);
- a member with another type, a wider type (`Object`), or a nullable member where the catalog has none
  (`argument_type_not_assignable`);
- an enum with a value the catalog does not list (`non_exhaustive_switch_expression`) or without one it lists
  (`undefined_enum_constant`);
- a union case that is not a subtype of the union, and a union that is not `sealed` (`non_exhaustive_switch_expression`);
- a flags type without the entry `fromBits(int)` (`undefined_method`), without the getter `bits` (`undefined_getter`), or
  whose `fromBits` takes a type that an `int` is not assignable to, `String` for one (`argument_type_not_assignable`).

**Not checked**, because the analyzer cannot say it:

- A member declared `dynamic` where the catalog gives a type is the one wider type that passes: Dart refuses an `Object`
  or `num` member where the catalog says `int` or `String` (`argument_type_not_assignable`), but a `dynamic` member is
  refused only under `strict-casts: true` (the analysis options of this repository set it; set it in the application).
  Without it the assignment is an implicit cast and, for a wrong value, throws a `TypeError` at run time inside the
  codec; no other wire form can be read or written.
- A member, enum value or class the library has and the catalog does not list: the codec never reads or writes it, so it is
  not on the wire and not seen. The catalog is the contract; the Dart tool has no catalog writer to compare it with the classes.
- The order of members (the codec writes the catalog's positions), `copyWith`, equality, immutability and defensive copies of
  lists (a generated class freezes its collections; a class of yours does what you wrote), and whether a type that the catalog
  marks abstract is abstract (an abstract type that is not a union is not named at all: its file is not written).
- That a flags class's `fromBits` refuses an undeclared bit, and that its `bits` has only declared ones: the reader refuses
  the wire integer before it calls `fromBits`, and the writer reads `bits` once and refuses it outside the mask (`flags-mask`),
  so the codec puts no undeclared bit on the wire and builds no value from one. (The client writes a flags path parameter as
  `bits` returns it, without that check: issue 62.) The mask of your class is hand-written and the
  codec's comes from the catalog: a `fromBits` that refuses a bit the catalog declares (after the catalog gained a member and
  the class did not) throws out of the reader on that peer's integer instead of refusing it with a reason, and a `fromBits` that
  builds a value with another `bits` is read back wrong. Both are defects of your class that the analyzer cannot see; update
  the class with the catalog.
- A `fromBits` that returns `dynamic`, or takes a parameter wider than `int` (`num`, `Object`): both pass `dart analyze` (a
  `dynamic` return is refused only under `strict-casts`, as for a `dynamic` member above). Any other return type than `T`
  (`Object`, `num`, `String`) and a parameter that an `int` is not assignable to are compile errors.
- The client defaults of the catalog (OT-CAT-110): the codec passes every member, so a default of your constructor is never used
  by it and is not compared with the catalog.
- Descriptions and `obsolete` texts.

A folder that held the default mode's output and moves to `types_library` is cleaned by the run: the types are rewritten as
codec files, and a `<name>.mapper.dart` whose library no longer declares its `part` is removed (`--check` reports it as
`stale`), as is `serialization_refused.dart`.

### Flags types

A flags type of the catalog is an integer on the wire (OT-WIRE-501), and the generated codec reads and writes that integer
through two public members of your type, and nothing else of it. There is no interface to implement and no annotation: the
codec calls them by name, so `dart analyze` over the generated folder is the check.

```dart
/// The rights on an account: a flags type of the catalog (`view` 1, `update` 2, `remove` 8).
final class Rights {
  const Rights._(this.bits);

  /// The value of the wire integer. Refuse every bit that no declared member has.
  factory Rights.fromBits(int bits) {
    if (bits & ~_mask != 0) {
      throw ArgumentError.value(bits, 'bits', 'has an undeclared bit');
    }
    return Rights._(bits);
  }

  static const Rights view = Rights._(1);
  static const Rights update = Rights._(2);
  static const Rights remove = Rights._(8);
  static const int _mask = 1 | 2 | 8;

  /// The wire integer.
  final int bits;

  @override
  bool operator ==(Object other) => other is Rights && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;
}
```

- `int get bits` is the integer the writer puts on the wire: a field, a getter, or the representation of an extension type.
- `T.fromBits(int bits)` returns a `T` (not `dynamic`) for an integer the codec has already judged: a `factory` constructor
  or a `static` method of that name (the fixtures have both). It takes an `int` (a `uint64` kind passes the 64-bit pattern,
  the same `int` that `bits` returns, so a member on bit 63 is negative; the generated flags types are tested on the Dart VM
  and on dart2wasm; there is no other integer type in a flags slot) and builds the value exactly: `T.fromBits(t.bits) == t`
  for every value the type holds, so the class needs value equality (the example has it).
- The **mask** is the OR of the values of the declared members, and it is not the OR of the constants you can write: a
  declared member may be several bits (`edit` = 6), and then a wire value of one of its bits (4) is valid although no member
  has that value. A value with a bit outside the mask is refused by the **reader** with `flags-mask` before it calls
  `fromBits`, so the codec is the one place of the wire rule; zero is valid. `fromBits` refuses the same bits for a direct
  caller (the generated one throws a `WireException` with `flags-mask`, yours may throw what you like), because a value of the
  type with an undeclared bit would be refused by the writer later, at run time. The writer judges `bits` against the mask too.
- The integer is the only wire form: a string, a fraction (`3.0`, `1.5`), an exponent and a boolean are refused by the reader
  as for every integer slot, and `fromBits` is never called with them.

The flags type the generator writes in the default mode has this shape too (an extension type over `int` with the constants
and the set operators; its `fromBits` throws a `WireException` with `flags-mask`), and the codec text is the same in both
modes (`generator_existing_types_test.dart`).

### Names

`types_library` is one library: every type of the catalog is a top-level name of it, spelled as in the catalog. There is no
rename and no map from names to libraries (an open need, not a speculative option). An application whose classes live in
several libraries, or under other names, writes a small library of its own that exports them
(`export 'src/a.dart' show Note;`) and names that one.

## What is generated

One file per catalog type, `<snake_case_name>.dart`. A union and every type that has it in its parent chain share one file,
because a Dart `sealed` class and its subtypes must be in one library.

| Catalog | Dart |
| --- | --- |
| `object` | an immutable class with `final` fields, a `const` constructor where no member needs a copy, every member `required`; `@MappableClass` generates `copyWith`, `==`, `hashCode` and `toString` only |
| `object` with `parameters` | a generic class (`Page<T>`); one codec per closed use that the catalog contains, `PageOfInt32Codec` |
| `object` with `parent` | `extends` the parent, `abstract class` for an abstract one |
| `union` | a `sealed class` with `final class` cases: an exhaustive `switch` |
| `enum` | a Dart `enum`; its integer lives in the codec |
| `enum` with `flags` | an extension type over `int`: a complete immutable bit-set value type (see below) |
| `uuid` | `UuidValue` of `package:uuid`, everywhere: member, list element, map key and value, type argument |
| `uri` | `UriValue` of `package:open_transport`: the wire text beside a `dart:core` `Uri`, equal when the texts are equal (OT-WIRE-422); never a map key, a path parameter or a `clientDefault` (the reader refuses them with `invalid-map-key`, `invalid-parameter-type` and `client-default-ineligible`) |
| `list`, `map`, `nullable` | `List<T>`, `Map<String, V>` or `Map<UuidValue, V>`, `T?`; held unmodifiable, all the way down |
| `bytes` | `Uint8List`, held as an unmodifiable view of a copy |
| `json` | the `JsonValue` tree of `package:open_transport` |
| the other kinds | the `dart` column of `spec/slots.json`: `Uint64`, `Int128`, `Float16`, `Decimal128`, `OffsetDateTime`, `LocalDate`, `LocalTime`, `Duration`, ... |

A flags type is a complete immutable bit-set value type, `extension type const Rights._(int _bits)`. It has the declared constants
(`Rights.view`), `none` (zero) and `all` (every declared bit) unless the catalog declares members of those names, `bits` (the
integer, read only), `isEmpty`, `isNotEmpty`, `contains(other)` (all bits of `other`), `containsAny(other)`, the operators `|`, `&`,
`^`, `-` (and `without`) and `~` (the complement **within the declared bits**), `values` (the declared members that are set, in
ascending by value; a member of value 0 is never listed) and `describe()` (`Rights(view|update)`, `Rights(none)`). An extension type
cannot override `toString`, so `'$rights'` prints the integer; `describe()` is the readable form. The one way to build a value from
an integer is `Rights.fromBits(int)`, which throws a `WireException` with `flags-mask` for a bit outside the declared bits, so
every operator works on values that have declared bits only and its result has declared bits only; `3 as Rights`
is an app-code cast, and the writer still refuses a value with an undeclared bit (`flags-mask`). The reader refuses an undeclared
bit (no silent mask), a negative value, a fraction, a string and every other wrong form; a combined value is the one integer
(`Rights.view | Rights.update` is `3` on both wires). A flags member called `none` must be 0 and one called `all` every declared bit (`flags-member-named-none-nonzero`,
`flags-member-named-all-partial`); a flags member named `bits`, `isEmpty`, `isNotEmpty`, `contains`,
`containsAny`, `without`, `describe`, `values` or `fromBits` is refused as `reserved-member-name`.

Next to each type is its codec class, `abstract final class <Name>Codec`, with four static functions:

```dart
final writer = JsonWriter();
final reason = Flat5Codec.writeJson(writer, value);      // WireReason.none, or the first refusal
final reader = JsonReader(bytes);
final read = Flat5Codec.readJson(reader);                // the value, or null with reader.reason set
final done = reader.finish();                            // WireReason.trailingBytes when more follows
// and writeMessagePack / readMessagePack with MessagePackWriter / MessagePackReader
```

Members are written in position order, a MessagePack object is an array of exactly N items, a union is `[case rank, members]`,
a null is `c0` or `null`, a map is written in the order of its keys' bytes, and a reader refuses every other form with a
named `WireReason`. Nothing here is configurable, there is no reflection, and the codecs are plain functions over the
readers and writers of `package:open_transport`.

From the catalog's `services`, the generator writes typed session clients over `SessionClient`: one `final` class per
service (`Pascal(id)Client`) and per hub (`Pascal(id)HubClient`), methods per session operation (unary `Future<T>`,
server-stream `Stream<T>`, client-stream and duplex typed handles), a record handle (snapshot, `changes`, typed `edit`),
a client-channel of typed pushes, and `{Library}Problem` wrapping the session `Problem`. REST-only operations are omitted.

Catalog text that reaches generated source goes through the same escaped-literal rules as `clientDefault`.
The generated readers apply backpressure by not reading (OT-SES-351): a paused subscription stops its reader. The
record handle reads only while `changes` has an active listener, cancelling `changes` does not reset the stream
(only `dispose` does), and a handle dropped without `dispose` holds one stream for the life of the session.

### A session-only operation of a hub

A `unary`, `server-stream` or `client-stream` operation **of a hub** may list the session pair only
(`"transports": ["websocket", "webtransport"]`, no `rest`; OT-CAT-061, `OpenTransport` design lock D1 amended, spec C17). Outside a
hub the same shapes must still list `rest` (`invalid-transports`), and `duplex` and `push` are unchanged. Such an
operation has no REST route (the spec has a REST host answer 405 `not-allowed`; this package has none) and is not in the
OpenAPI document of the spec; it is called on the session only, through the generated hub client:

```json
{ "id": "readings", "pattern": "readings", "operations": [
  { "name": "Latest", "pattern": "latest", "shape": "unary", "method": "GET",
    "transports": ["websocket", "webtransport"], "parameters": [], "response": "Reading", "problems": [] } ] }
```

```dart
final readings = ReadingsHubClient(session);   // over a handshaken SessionClient
final latest = await readings.latest();        // OPEN v1/readings/latest, END; one MESSAGE, END
```

A server-stream is `Stream<T> follow(Request request)` and a client-stream is `Future<T> submit(Stream<Request> request)`,
as for an operation that also lists `rest`; the method, the `OPEN` key (the composed path) and the frames do not depend on
`rest` being listed. A session-only operation is judged like any other: a session opened with no token is answered 401
`unauthenticated` unless the catalog marks the operation anonymous.

## Immutability and equality

A generated DTO has no setter, no mutable field and no default value. A collection or `bytes` member is copied into an
unmodifiable one by the constructor, so `add`, `remove`, `clear`, an index assignment and a cast to the mutable interface all
throw `UnsupportedError`, and changing the list that was passed in changes nothing. Equality compares members, and collections
by their items. `copyWith` returns a new value and leaves the original unchanged.

A closed generic never takes a list, map or bytes as a type argument: the catalog refuses it
(`generic-argument-is-collection`), so a generic class holds a scalar or a DTO in a `T`, and a DTO freezes its own
collections. One case remains: Dart lets code instantiate a generic class by hand with a collection that no catalog closes
(`Page<List<String>>`); the generated code then holds what it is given. No generated reader, codec or client builds one
(open point S5-Q13).

`dart_mappable` generates no `toMap`, `fromMap`, `toJson` or `fromJson`: its methods are limited to `copy`, `equals` and
`stringify`. Every generated class also carries a hook (`SerializationRefused`, in `serialization_refused.dart`) that makes the
mapper of the class throw on every encode and decode, `MapperContainer.globals` included, so no second wire form is reachable
from a DTO; `copyWith`, `==`, `hashCode` and `toString` are not affected (open point S5-Q6).

## Refusals

The generator checks the structure it consumes and every rule whose violation would make the generated code wrong, and reports
the codes of `catalog.md` section 12 at JSON pointers. `CatalogCheck` (`tools/CatalogCheck` of the specification repository)
is the conformance validator of the format; the generator is not a second one. It does check the service, hub and
operation rules whose violation would make a generated client wrong (OT-CAT-060 to 080, 111, and the anonymous marker
of an operation, OT-CAT-120 and 121), and reports the same codes at the same pointers as `refusals.json`. An operation the
catalog marks anonymous (`"security": { "anonymous": true }`) has the same generated signature as any other; its doc
comment says that a session opened with no token may call it.

Catalog text is data: a title, description or obsolete message is written into a comment line by line, whatever line
terminator it holds (`\r`, `\n`, `\r\n`, U+0085, U+2028, U+2029), and every character that `catalog.md` OT-CAT-011 refuses
(a control character other than line feed and tab, U+2028 and U+2029, a bidirectional control or another invisible formatting
character, a private-use character, a noncharacter, a lone surrogate) is refused as `invalid-text` at its pointer. A Dartdoc
directive in the text (`{@template x}`, a leading `@`) is written inert, so catalog text can never add one. The terminal never receives a raw escape
sequence from a catalog: every message and the title are printed with control characters escaped.

Every input ends as a finding or a file, never as a crash: a number beyond any integer in `format`, a `closedUses` entry over
4,096 characters, a type parameter named like a core or runtime type (`String`, `List`, `Duration`, ...:
`reserved-type-parameter-name`), a type
expression nested more than 64 collections and generic uses deep (`type-nesting-too-deep`: no value that deep can be read,
OT-WIRE-600), a closed generic with a list, map or bytes as a type argument (`generic-argument-is-collection`), a class whose type text exceeds 8,192
characters (`class-too-complex`, at its type, before anything is written), a catalog whose classes need more than 1 MiB of type
text together (`catalog-too-complex`, at the type that passes it), more than 8 MiB of unformatted source (`output-too-large`:
the generator counts what it writes and stops as soon as the total passes the limit, before formatting), a file that does not format or an IO failure (`generator-failure`, or a message
and exit 1). A config or catalog that cannot be read, is not UTF-8, is a directory or is larger than 16 MiB (`catalog-too-large`)
is a finding or a usage message (exit 64 for the config, 1 for the catalog), never a stack trace. Whatever can fail before a
file is written (the catalog, the limits, the packages `build_runner` needs) is checked first, so a refused run writes nothing. The generator refuses to write
through a symbolic link. An extra positional argument is a usage error (64).

A member type of more than 80 characters is named by a public alias, `<Type><Member>` (`typedef BoxItems = ...`), over a chain
of private aliases, so its text is written once instead of in the field, the constructor and the copy: the formatter's time
grows steeply with the length of a line of nested type arguments. The alias is never a name the generated file uses: when
`<Type><Member>` is a reserved, runtime, `dart_mappable` or core name (`Uint8` with a long `list` member would be `Uint8List`), a
type, a derived name or a codec name of the catalog, a type parameter of its class, or an alias named before it, the alias is
`<Type><Member>Type`, then `...Type2`, `...Type3`, going through the types sorted by name and the members of each by position, so
no name depends on the order of the arrays of the catalog (the spec leaves them unordered). The whole output is the same for any
order of `types` and `members` (`generator_order_test.dart`); the declared values of an enum or flags type are written ascending.

A wire member name or enum member name that is a reserved word of Dart (`class`, `in`, `new`, ...) or a lower-case core type
name (`int`, `double`, `num`, `bool`, `dynamic`) is refused as `reserved-word`: the generator never renames a member. A type whose
generated names would collide (`Flat5` beside `Flat5Codec` or `Flat5Mapper`) is refused as `generated-name-collision`, and
a type named like the runtime or `dart_mappable` (`WireReason`, `Field`) as `reserved-type-name`.

## Platforms

The generator writes LF line ends and `--check` compares bytes, so a checkout of the output folder must keep LF
(`*.dart text eol=lf` in `.gitattributes`, as this repository does for its fixtures). The Dart VM and dart2wasm are the targets;
dart2js is unsupported for 1.0. Where the `int` is not exact (dart2js) every generated codec throws the runtime's error
when its reader or writer is created, because `package:open_transport` does (the way this package meets OT-WIRE-701);
the test listed below checks it in Chrome.

## Replacing swagger_parser

An app that generates its DTOs and clients from an OpenAPI document with `swagger_parser` moves to this generator by its
catalog:

1. **Add** `open_transport_generator` as a dev dependency, and `open_transport`, `dart_mappable` and `uuid` as dependencies
   (`build_runner` and `dart_mappable_builder` stay or are added as dev dependencies).
2. **Write** `open_transport.yaml` (above) in place of `swagger_parser.yaml`, with the catalog of the API as the input.
3. **Run** `dart run open_transport_generator:generate --config open_transport.yaml` where `dart run swagger_parser` ran.
4. **Import** the barrel file (`api.dart`) where the generated DTO files were imported.

What changes at a call site:

- A DTO is immutable. Where code changed a field (`note.text = 'x'`) it uses `note.copyWith(text: 'x')`; a list or map of a
  DTO cannot be changed in place, so code builds the list it wants and passes it to the constructor or to `copyWith`.
- Every constructor parameter is `required`, a nullable one included, except a member whose catalog entry carries
  `clientDefault` (OT-CAT-110): that parameter is named and defaults to the constant. The writer still writes the
  member; a reader still refuses a frame that omits it. A member without the key stays required.
- A URL or URI that was a `String` or a `Uri` is a `UriValue` (`UriValue.parse('https://example.com/')`): `value.text` is what is on
  the wire and `value.uri` is the `Uri` for a program's own allow-list; the codec checks syntax only (OT-WIRE-420).
- An id that was a `String` is a `UuidValue` (`UuidValue.fromString('...')`); a map keyed by a uuid is a `Map<UuidValue, V>`.
- A date is an `OffsetDateTime`, `LocalDate` or `LocalTime`, a duration a `Duration`, money a `Decimal128`, a 64-bit unsigned
  integer a `Uint64`, and a `json` value a `JsonValue`; none of them is a `DateTime`, a `double` or a `dynamic`.
- A DTO has no `toJson` and no `fromJson`. Reading and writing go through the codec of the type
  (`NoteCodec.readJson`, `NoteCodec.writeMessagePack`), which refuses every form but the specified one with a `WireReason`
  instead of guessing.
- An enum is a Dart `enum` and a flags type an extension type with the set operators (below); both are integers on the wire.
- A union is a `sealed class`, so a `switch` over it must cover every case.

## Development

The tests and tools named here are in the repository (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart>), not in the pub.dev archive.

```text
dart pub get
dart run tool/embed_spec.dart                         # the spec files for the browser run
dart test                                             # the Dart VM (the tests tagged slow are left out)
dart test -P slow                                     # the wall-clock bounds on large catalogs
dart test -p chrome --compiler dart2wasm test/generated_objects_vectors_test.dart test/generated_rich_test.dart \
  test/generated_family_test.dart test/generated_frozen_test.dart test/generated_mapper_refusal_test.dart test/generated_flags_test.dart \
  test/generated_client_defaults_test.dart test/generated_desk_clients_test.dart test/generated_duplex_hub_test.dart
dart test -p chrome test/generated_dart2js_refusal_test.dart
dart run tool/regenerate_fixtures.dart                # objects, rich, client_defaults, duplex_hub, session_scenarios, family, frozen, desk, existing_types
```

The tests read the specification from the folder in `OPENTRANSPORT_SPEC`, else from the sibling `OpenTransport` checkout.
`CatalogCheck` is built from a `git archive` of that checkout into the worktree's git-ignored `.scratch` folder and needs
`dotnet` and `git`; a missing tool fails the test, it is never skipped.

## License

`open_transport_generator` is **source-available** under the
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
