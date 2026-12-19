# Changelog

## 0.2.0

- Spec pin 20b65f23 (C32, `lockVersion` 16, P135, issue 133): unified three-state `security.roles` (nearest-wins operation → hub → service → `[]`). `roles: null` on an operation is anonymous and overrides any parent; `[]` and omitted `service.security` are deny-all; a non-empty list is any-of. The reader stores `security` as written (OT-CAT-100: omitted ≠ `{roles:[]}` ≠ `{roles:null}`), refuses a legacy `anonymous` key and `roles: null` on a service or hub as `schema`, reports `anonymous-on-push` and `anonymous-on-record` at `<operation>/security/roles`, and there is no `anonymous-with-roles`. Role grammar is OT-CAT-010 (`invalid-name`); duplicates are `schema`; `roles-order` applies to operation arrays (OT-CAT-122). The 11 `anonymous-*` cases of `refusals.json` (456 cases) are compared. The C32 pairs file (63 cases) has the named drift ids present (`drift.anonymous-marker-added`, `drift.operation-roles-empty-to-null`, `drift.service-omitted-to-empty-roles`); pair findings stay CatalogCheck/CatalogBreakingDiff. OT-CAT-100 as-written `security` storage is proven on `anonymous.catalog.json`. Generated clients mark `roles: null` methods the same way as before.
- Spec pin a059841 (spec main at the time): the catalog reader follows the spec of issue 103 (the first alignment pull request that moves the pin).
  - **OT-CAT-060.** `method` exists exactly when the operation lists `rest` (`invalid-method`, at the operation when it is missing and at the key when it is there); a `push` has no `request` (`request-not-allowed`). `OperationDecl.method` is nullable.
  - **Numbers (OT-CAT-004 and section 1).** Every number of a catalog is an integer in canonical text of at most 40 characters, judged in the shape layer wherever it stands (`schema`, at the number): a fraction, an exponent or a longer token is refused before any rule or any `BigInt` reads it.
  - **New findings.** `problems-order` and `roles-order` (OT-CAT-063, OT-CAT-122), `nullable-operation-type` (OT-CAT-064), `parent-chain-too-deep` (OT-CAT-021: at most 64 ancestors), `reserved-parameter-name` and `generated-name-collision` for the `Session` field and the `OpenClientChannel` method (OT-CAT-095, now findings of the reader and no longer of the emitter), `duplicate-path` for hub roots (by template, case and across services, OT-CAT-070), a `pattern` of at most 8,192 code points (OT-CAT-071), and a role that is no string is `schema`.
  - **Generic templates (OT-CAT-022).** One budget for the whole catalog, and no other: 16,384 distinct closed uses, 1,024 parts for a closed use and for each closed member, 1,048,576 parts for all closed members; the one `generic-instantiation-limit` is reported where the closing first reaches a limit; a template is judged as it is declared and only closed uses are closed; closed uses are keyed by structure and never by text (a catalog of closed uses of 3,000-character names takes 2 s, from 48 s). The finite-value pass (OT-CAT-023) is the fixed point of the reference over the declared templates: it closes nothing, has no budget and runs on every catalog; a template refused as non-regular is taken to have a value; `uninhabitable-type` next to a limit or a non-regular generic is reported. The client-default walk reports no limit of its own.
  - **Review fixes of that reader.** The entries of `closedUses` are closed into the one map of the catalog, so a closed use that two of them reach is counted once and the 16,384 count the entries too; the walk of OT-CAT-111 starts at the entries of `closedUses` (not at every closed use), has no count of steps, no depth and no text of its own, uses no stack of calls, and walks the closed members that closing made; a map is one part (its key is none); the members of a type are closed before its parent; the closed uses are ordered by structure (kinds, then parameters, lists, nullables, maps, then named types, each by its parts), so the codecs generated for them can come in another order than before, and no text of a closed use is ever made; the entries that another entry reaches are found over the components of one graph, not by a search for each entry, from the closed uses that an entry writes (its arguments too) and without the closed uses of a template that one closing refused (what the rest of the catalog names is found the same way); the major and the minor of `format` are compared as text; the chain of a type is walked once for the catalog (a chain of 50,000 types was quadratic); the shape of the services is judged with the shape of the types, before any rule (OT-CAT-071).
  - **Parse-depth guard (OT-CAT-022, issue 122).** A type expression that nests more than 130 syntactic levels is refused (`type-nesting-too-deep`) before it is built; the 64 levels of OT-CAT-053 are judged after it is built, as before. The text of a type is at most 4,096 characters (OT-CAT-052), so a text of 100,000 levels is `schema` at once. The vector `redundant-closed-use.held-in-the-arguments-of-another-entry-whose-template-ignores-them` (issue 124) passes: closed uses are keyed by structure, and the entry's own arguments are not followed.
  - **The generated clients** fail a call that was in flight when the session ended (a close, a lost connection) with `SessionCancelled`, and no longer with `missing-end` (OT-SES-241, OT-SES-264); the `SessionCancelled` holds the failure that ended the session as its `cause` (`SessionClient.endCause`); the problem class of a client holds the status and, for a protocol problem, its code (`ProblemCodes.protocolCodeOf`), and no text of the peer (OT-SES-404). The checks of the emitter that the catalog check makes first (the `session` and `request` names, `openClientChannel`) are gone from it.
  - Tests: every case of `refusals.json` is compared (none is left in `notCompared`); the tests of the old work budget (`generator_limits_test.dart`, `generator_slow_test.dart`) say what the new rules do instead (a chain of more than 64 ancestors is refused once, in under ten seconds, where a chain of 45,000 types was listed); the committed fixtures are regenerated (`rich` has the types `More` and `Wrapper`, the session scenarios a client-stream `links`).
- First publication on pub.dev (`0.2.0-beta.N`, then `0.2.0`). It has a `LICENSE` of its own. The archive holds `bin`,
  `lib`, the README, the CHANGELOG and the LICENSE; the tests, the tools and the design note under `docs` stay in
  the repository (the note is out of date, issue 25). The code it generates needs `open_transport` of the same
  release in the application's own dependencies.
- The catalog reader refuses a present null as it refuses any other value that is not the array the schema names (issue 76):
  root `services`, object `parameters`, union `members`, and operation `transports`, `problems` and `parameters` are
  `schema` at their pointer; they were read as absent or as empty. A key that is absent is judged as before.
- The reader's work grows with the size of the catalog, not with its square or cube (issue 78). The chain of every type
  (its top, how many members the levels above rank, which members repeat a wire name above) is found once in one pass
  parent first, and `parent-cycle`, the member names, the positions, `union-subtype-not-case` and
  `union-case-not-derived` read it; before, each type walked its chain again and built it by inserting at the front
  (3,000 types in one chain took 35 s and 6,000 took 283 s). `non-regular-generic` takes the strongly connected
  components of the templates once instead of searching the graph for each use. The case-collision check of file names,
  the union tag ranks and `case-of-two-unions` use a map, and a type parameter is looked up in a set. The same for the
  declared values of an enum a `clientDefault` is judged against, for the mounts of the services (a map of the folded
  routes in place of a comparison with every earlier mount), for the reserved routes (a path is tried only at the lengths of the reserved routes),
  and for the case types of a union that a record hub carries. The tests that time these run with `dart test -P slow`: a
  chain of 50,000 types, 60,000 types, a union of 30,000 cases, a parent of 40,000 members with 40,000 children, an enum
  of 40,000 values, 6,000 services, 20,000 hubs, a path of 200,000 segments.
- `Catalog.wireMembers` walks up the chain of a type in a loop and sorts once, so the depth of a chain is no depth of the
  stack, and the record check of a hub finds the `id` member of a chain once per type.

## 0.1.0

- Flags types against existing types (issue 61): `types_library` no longer refuses a catalog with a flags type
  (`existing-types-flags` is gone). The codec of a flags type reads `value.bits` and builds the value with `T.fromBits(int)`
  after it judged the wire integer against the mask of the declared values (`flags-mask`), in both modes, so a class of the
  application needs the getter `int get bits` and the entry `T.fromBits(int)` (a `factory` constructor or a `static` method; its
  README section "Flags types" has the shape). The flags type the generator writes gained `factory T.fromBits(int bits)`,
  the one way to build a value from an integer, which throws a `WireException` with `flags-mask` for a bit outside the
  declared bits; a flags member named `fromBits` is a `reserved-member-name`. A flags class without the entry or the getter
  fails `dart analyze`. No spec change (OT-WIRE-501 and OT-CAT-030 are unchanged), no change to `open_transport`.

- The duplex-hub fixture models `authorizeUrl` as a `uri` member (issue 57, spec commit a60e383, OT-WIRE-420): the
  generated member of `AccountAuthorize` is a `UriValue`, written with `writeUri` and read with `readUri` on both
  wires. The committed `duplex_hub` fixture is regenerated with `tool/regenerate_fixtures.dart` (the class and its
  mapper part), and `generated_duplex_hub_test.dart` sends a `UriValue` through the generated client. No generator
  change: the `uri` kind of issue 55 already emitted it.

- Codecs and clients against types that already exist (issue 56): the config key `types_library`, a package URI of a library
  that holds the catalog's types, writes the codecs, the clients, the problem class and the barrel and no type declaration, no
  `dart_mappable` part, no `serialization_refused.dart` and no `build_runner` step (`build_runner: true` beside it is refused).
  Each file imports the names it uses with `show`; the analyzer over the output is the check that the classes match the
  catalog (a missing type, member, constructor parameter, enum value or union case, a member of another type, an enum with an
  extra or a missing value, a union that is not `sealed` and a union case that is not a subtype fail `dart analyze`). The README says which class shape the codecs need
  and what is not checked. A catalog with a flags type was refused then (`existing-types-flags`); issue 61 above lifts it. No spec
  change. The fixture package `test/fixtures/existing_contracts` (hand-written classes) is a workspace member; the tests run a
  duplex call and a unary call over the in-memory session against it, refuse other wire forms, and analyse the output of
  `desk`, `family`, `client_defaults` and `session_scenarios` against the types the default mode wrote.

- A `uri` kind (issue 55, spec commit 5728bc4, OT-WIRE-420 to 422, point P82, design lock C18): the reader accepts
  the kind (27 leaf kinds), the generated type of a `uri` member, list item, map value or nullable is `UriValue` of
  `package:open_transport`, and the generated codecs call `readUri` and `writeUri`. A `uri` as a map key, a path
  parameter or a `clientDefault` is refused with the codes of `refusals.json` (`invalid-map-key.uri`,
  `invalid-parameter-type.uri`, `client-default-ineligible.uri`; the test names them). `UriValue` is a reserved
  generated-library name. The committed fixtures `rich` (`uriList`, `uriValue`) and `session_scenarios` (type `Link`,
  `ItemsHubClient.link`) are regenerated. `uri-round-trip` of `operations.json` is walked in
  `generated_uri_scenarios_test.dart` through the generated client on both transports and both codecs. The four
  scenarios of a server subject are classified out of scope (this library has no typed server; `conformance_test.dart`
  fails on a `uri-*` scenario that is not classified), and the same test file checks the reason the generated reader
  gives for the request of each on both wires, which is not a walk of them.

- Session-only hub operations (issue 54, spec commit b0c1f42, OT-CAT-061, `OpenTransport` design lock D1 amended, spec C17): a `unary`,
  `server-stream` or `client-stream` operation of a hub may list the session pair only. The reader refuses a
  non-duplex operation without `rest` only outside a hub, with the message of the shared validator ("outside a hub");
  `duplex` and `push` are unchanged. The emitter keys on the session transports, so the hub client already had the
  method, the `OPEN` key and the frames for it: the change is the one rule of `service_rules.dart`, and the
  committed `session_scenarios` fixture now holds the client of hub `local`. The 365 cases of `refusals.json`, the
  valid `session-only-hub.catalog.json` and the scenarios `hub-session-only-unary`, `-server-stream` and
  `-client-stream` (through the generated client, both transports and both codecs) run. The spec move also brings the
  OT-SES-262 refresh scenarios and `anonymous-expiry-from-authenticated`, classified as later slice (issues 53, 52).

- The anonymous-operation marker of the catalog (issue 85, spec commit abfab39, OT-CAT-120 and 121): the reader accepts
  `security: { "anonymous": true }` on an operation, refuses every other form as `schema` at the pointer of the
  offending key (`false`, a string, a number, `null`, an empty `security`, `roles` or an unknown key on an operation,
  `anonymous` on a hub or a service) and reports `anonymous-on-push`, `anonymous-on-record` and `anonymous-with-roles`.
  `OperationDecl.anonymous` carries the marker; a generated method says in its doc comment that a session opened with
  no token may call it, and no signature changes. A hub or service `security` without `roles` is `schema` once, at
  `/security` (it was also reported at `/security/roles`). The 18 `anonymous-*` cases of `refusals.json` are compared
  with every code, none left out; the client scenario (a null-token session calls `v1/public/welcome`, any other
  operation is the server's 401) runs through the generated client of the scenario catalog against a scripted peer.

- Leftovers of PR 23 (issues 26, 27, 28). A `clientDefault` that is not a canonical integer (`1.5`, `1e2`, `-0`) on
  an integer or enum slot is `schema` only, as `position` and enum `value` are, not `client-default-kind`. The text of
  a string `clientDefault` is judged (OT-CAT-011) only once the slot is an eligible string slot; an ineligible slot is
  `client-default-ineligible` only. A constructor lists every `required` parameter before every defaulted one, each
  group in wire order, so an inherited default beside a required own member passes
  `always_put_required_named_parameters_first`.

- Operation summaries and descriptions in doc comments go through `docEscape` (issue 45): `[Type]`, angle brackets
  and a Dartdoc directive are text, not a reference, HTML or a directive.
- Session and push operations are emitted by composed path, then name (issue 46): two catalogs that differ only in
  operation order emit the same files. The committed fixtures and goldens that had another order are regenerated.
- A duplex operation named `Open` on a hub without a record gets its `OpenCall` handle (issue 59); the record
  handle replaces it only on a record hub (`spec/catalog.md` requires `Open` there and reserves it nowhere else).
  The client used to name a class it did not emit and did not compile.

- The five record-hub scenarios of `conformance/scenarios/record-hub.json` (issue 41, as OpenTransport.NET PR 172):
  stale-patch-conflict (a typed 409 with the app's `type`, then a new `OPEN` resynchronises), refused-patch-kept-open
  (`boardRejected` in band, the next patch applies), patch-validation (a typed 422 with `errors[0].path`),
  deleted-by-another-writer (the deletion case, then `changes` ends) and stop-watching (`dispose` resets `cancel`,
  `changes` ends, no close code). They run through a new committed fixture, the generated client of the spec's
  scenario catalog (`test/fixtures/out/session_scenarios`), against a scripted record hub on both transports. The
  generated client already handled all five; the tests are new coverage, not a fix.

- Generated unary, server-stream and client-stream calls and the `close()` of a duplex call finish the client
  direction right after `END` (OT-SES-330, issue 75). The desk end-to-end test now also drives the client-stream
  and duplex calls of a generated client and records the frames and `finish` of every call (issue 53, partly).

- A test pins that no generated file takes, builds or reads an address (`Uri`, a URL, `dart:io`,
  `OT_BASE_ADDRESS`): the address is injected where the session is opened (issue 31). The generated output is
  unchanged.

- The generator accepts the spec fixture `conformance/catalog/duplex-hub.catalog.json` (OpenTransport issue 40): a duplex
  hub with one typed stream union, no push. Two findings of the first run on it are fixed. An operation named like a
  local of its emitted method (`Stream`, `Request`, `Frame`, `Channel`) was refused as `generated-name-collision`; the
  method `stream()` shadows nothing its body uses, so only `Session` (the field of the client) and `OpenClientChannel`
  (a hub with a push) are refused as operation names; a path parameter named like a local is still refused. A client
  file for a hub with only duplex or server-stream operations carried the unused helper `_requireFrame`
  (`unused_element`); it is written only where `_readMessage` or `_readUnary` is. The other generated fixtures are
  byte-identical.
- Generated session clients read only while the consumer is not paused (OT-SES-351: a receiver applies backpressure
  by not reading). A paused server-stream, duplex-reply or `pushes` subscription stops its reader at the next frame,
  and the reader resumes when the subscription does; at most the frame in flight is held beyond the transport's own
  queue. A record handle starts its reader paused and resumes it on the first `changes` listener, so a handle nobody
  listens to keeps no snapshot. Cancelling the `changes` subscription leaves the reader paused and does not reset the
  record stream (the spec does not say what a cancel means, OpenTransport issue 59): `edit` still writes, and
  `dispose` is the only reset (`cancel`, OT-SES-705) and now completes for a handle that was never listened to,
  paused, or cancelled. A paused or abandoned subscription holds one stream until it is cancelled (`pushes`, streams)
  or disposed (record handle); a handle dropped without `dispose` holds one stream slot for the session's life.
- Typed session clients from the catalog's `services`: one `final` class per service and hub over
  `package:open_transport/session.dart` (`SessionClient.openCall` / `openClientChannel`). Unary methods return
  `Future<TResponse>`, server-stream `Stream<T>`, client-stream and duplex typed handles, a record hub a typed handle
  (snapshot, `changes`, `edit`), pushes a sealed `{Hub}HubPush` hierarchy, and problems `{Library}Problem` wrapping
  the session `Problem`. REST-only operations are omitted. The C# Notes `catalog.json` was not on
  OpenTransport.NET `wp/s7f-hub-generator`; the fixture is `test/fixtures/catalogs/desk.catalog.json` (CatalogCheck
  clean). Generated clients depend only on the abstract session API.
- A catalog `clientDefault` (OT-CAT-110) on an eligible request-only member becomes a named constructor default on the
  generated DTO (`this.x = <literal>`, not `required`): boolean, the ten integer kinds, a plain enum as `Type.caseName`,
  a string as an escaped single-quoted literal, or `null` of a nullable of those. The field stays `final`. The writer
  still writes the member; the reader still requires it. A member without the key stays `required`. Integers above 2^53
  use the existing two 32-bit halves, which are compile-time constants; `uint64` is `const Uint64.fromBits(...)`,
  `int128`/`uint128` are `const Type.fromParts(...)`. The catalog reader reports the OT-CAT-110 codes of
  `refusals.json` and OT-CAT-111 (`client-default-on-read`, `client-default-not-request`) by walking services. The
  fixture is `conformance/catalog/client-defaults.catalog.json` (`Draft.literal` is `say "hi" \\ $ {x} café`).
- First release, phase 1 of the Dart generator: types and codecs from an OpenTransport catalog (format 1.0). One command,
  `dart run open_transport_generator:generate --config open_transport.yaml`, one config file (`catalog`, `output`, `library`,
  `build_runner`; no wire option), deterministic output (a second run changes nothing), loud errors (the codes of
  `catalog.md` at JSON pointers, exit 1; usage and config errors exit 64; `--check` for CI).
- Generates immutable DTOs (`final` fields, `required` constructor parameters, a `const` constructor where no member needs a
  copy, collections and `bytes` held unmodifiable all the way down) with `@MappableClass` limited to `copyWith`, `==`, `hashCode` and
  `toString`; Dart `enum`s; flags as an extension type over `int`; unions as `sealed class` with `final class` cases; generics
  as generic classes with one codec per closed use; `UuidValue` for every `uuid`, `Map<UuidValue, V>` for a `map<uuid,V>`.
- Generates the strict codecs `writeJson`, `readJson`, `writeMessagePack` and `readMessagePack` per type (members in position
  order, positional MessagePack arrays, unions as `[case rank, members]`, maps written in the order of their keys' bytes) as plain
  functions over the readers and writers of `package:open_transport`.
- The catalog is read with a lossless integer parser (no `double` ever), checked for the structure the generator consumes and
  for every rule whose violation would make the generated code wrong; the findings of `conformance/catalog/refusals.json` within
  those rules are reported with the same codes at the same pointers. A wire member or enum member that is a reserved word of Dart
  is refused as `reserved-word` (`catalog.md` OT-CAT-093), as are the lower-case core type names `int`, `double`, `num`, `bool` and
  `dynamic`, which a field cannot be named.
- Review round 1: catalog text is data (one comment writer, forbidden characters refused, terminal output escaped); every
  input is a finding or a file (numbers, long `closedUses` entries, core-type parameters, positional arguments, IO and formatter failures,
  `type-nesting-too-deep` beyond 64, `output-too-large` beyond 8 MiB); every generated class carries a hook that makes the
  `dart_mappable` mapper throw on every encode and decode; a closed generic takes no collection as a type argument
  (`generic-argument-is-collection`), and a collection of collections is frozen by one function per type instead of nested
  expressions; `build_runner` runs with `--delete-conflicting-outputs`.
- Proof: all 192 cases of `objects.json` pass on both wires on the Dart VM and on dart2wasm, 99 with a generated type as the slot,
  9 through hand-written lists, maps and nullables of the test support over generated types, 84 through the runtime's own codecs
  only (79 `json` trees, 5 nullable slots); the generated codecs agree with the catalog-driven interpreter of `open_transport`
  on the vectors and on 10,000 mutations of them.
- Review round 2: the catalog's own `closedUses` replace the config key `generic_uses` (spec `4a4a000`); free text is refused as
  `invalid-text` by exactly OT-CAT-011; `nullable-type-parameter`, `reserved-type-parameter-name` and `redundant-closed-use` are
  reported; every generated field carries the refusing hook too, so `instantiate`, `Field.encode` and `Field.decode` refuse as
  well as the container routes; an unreadable or non-UTF-8 config, an unreadable, non-UTF-8, oversized or non-file catalog is a
  finding, never a stack trace; no write through a symbolic link; a Dartdoc directive in catalog text is inert.
- Flags are a complete immutable bit-set value type: `none`, `all`, `bits`, `isEmpty`, `isNotEmpty`, `contains`, `containsAny`, `values`,
  `describe()`, and the operators `|`, `&`, `^`, `-` (`without`) and `~` within the declared mask; no second wire form (the reader still refuses
  undeclared bits). The way to build one from an integer came with issue 61, `fromBits`.
- Review round 4: the output is the same for any order of the catalog's `types` and `members` (alias names are chosen by type name and
  member position, the types of a file and the values of an enum are written sorted); a symbolic link at any target refuses the whole run
  before the first write; a flags member `none` must be 0 and `all` every declared bit.
- Review round 3 (final verification): a member alias never takes a name the generated file uses (`<Type><Member>Type`,
  `Type2`, ... when taken); the packages `build_runner` needs are checked before the first file is written; the generator stops as
  soon as the output passes 8 MiB (`output-too-large`) and refuses a catalog with more than 1 MiB of type text
  (`catalog-too-complex`), so a large catalog ends in a finding in seconds.
- Review round 3 (formatting time): a member type of more than 80 characters is named by a public alias over a chain of private
  aliases; a class with more than 8,192 characters of type text is refused as `class-too-complex` before anything is written.
- An integer above 2^53 in generated code (a `uint64` flags member from 2^63, an `int64` value) is two 32-bit halves, `0x80000000 << 32 | 0x1`, never a literal: dart2js refuses a literal that a JavaScript number cannot hold exactly, so a type with such a member failed to compile there instead of reaching the runtime's clear refusal. The VM and dart2wasm wrap the shift to the 64-bit pattern.
