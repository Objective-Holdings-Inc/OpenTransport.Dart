# OpenTransport.Dart

The Dart and Flutter implementation of [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport):
strict, hard-coded serialization (MessagePack and JSON), the session layer of `spec/session.md` over
an abstract duplex transport, and, in later slices, the native binding and the generator output.
Targets the Dart VM and dart2wasm.

Status: **pre-release**. The source is public under the MIT license; no package is published yet. Packages are published by the release process in [docs/release.md](docs/release.md).

## Layout

| Path | What |
| --- | --- |
| `packages/open_transport` | the runtime package: the IEEE number types, the strict MessagePack and JSON readers and writers, the object, union and `json` tree primitives on both wires, the exact decimal arithmetic (`package:open_transport/open_transport.dart`), and the session layer (`package:open_transport/session.dart`: `HELLO` / `AUTHENTICATE` / `REFRESH`, frame codec, connect checks) over an abstract duplex |
| `packages/open_transport_native` | native WebTransport binding of `DuplexSession` (Rust QUIC core over FFI) |
| `packages/open_transport_web` | browser WebTransport binding of `DuplexSession` |
| `packages/open_transport_websocket` | WebSocket fallback binding of `DuplexSession` (OT-SES-900), native `dart:io` client |
| `packages/open_transport/test` | unit tests and the shared vector runner (VM and dart2wasm) |
| `DESIGN-LOCK.md` | decisions that change only with the owner's say-so |

The spec, the slot table and the vectors live in the sibling repository `OpenTransport`
(`/repos/OpenTransport` beside this clone). The vector runner finds it through the `OPENTRANSPORT_SPEC`
environment variable or the sibling folder. The workflows check the spec out at the commit in `spec-pin.txt`.

## Base address

OpenTransport chooses no default host and no default port. A client takes the address of the service from the
host that runs it, and fails closed when none was injected. The contract is the same as in OpenTransport.NET:

| Source | Name | Shape | Rank |
| --- | --- | --- | --- |
| Connect | a `Uri` passed to `connectNativeSession` / `connectBrowserSession` (or to the helper below) | `Uri` | first, and it is the only address the library uses |
| Environment | `OT_BASE_ADDRESS` | URI string; on the VM the process environment, in a page the `--dart-define` of the same name | second, overrides the configuration value |
| Configuration | `OpenTransport:BaseAddress` | URI string the host passes in as a plain value | third |

`BaseAddress.resolve` (`package:open_transport/session.dart`), `nativeBaseAddress` (`package:open_transport_native`)
and `browserBaseAddress` (`package:open_transport_web`) apply that order. With no source they throw a
`BaseAddressException` that names all three. An empty or whitespace-only string is not set. A source that is set is
judged by one rule: the scheme is `https` or `wss` (`ws` only for a loopback host, so an injected address cannot
turn a session into cleartext to a remote host), there is a host, no userinfo, no query, no fragment and no port 0, and
a string has no control character (a trailing newline included). A refusal names that source, the next one is not
tried, and the value and its host are never printed. The connectors take `https` only today and refuse the rest
themselves. A listener binds port 0 and reports the
URI it was bound to; that reported URI is what the host injects. Discovery by session name is not done here.

Generated session clients wrap a connected `SessionClient` and never hold an address. Tests that need a server pass
the URI the test server reports; `packages/open_transport/test/no_default_address_test.dart` fails on a default host
name, a loopback or wildcard address or a fixed port in any package, fixture, golden or doc.

## Build and test

```text
dart pub get
dart format --set-exit-if-changed .
dart analyze --fatal-infos .
cd packages/open_transport
dart test
```

The same vectors run on dart2wasm in Chrome. A browser cannot read the spec checkout from disk, so a tool
copies the spec files into the git-ignored `test/generated/spec` first:

```text
cd packages/open_transport
dart run tool/embed_vectors.dart
dart test -p chrome --compiler dart2wasm test/vector_runner_test.dart test/session
```

`CHROME_EXECUTABLE` names the browser when it is not on the path. The runner reports, per file, how many
cases passed, are pending-owner, are out-of-scope and failed; failed must be 0.

`test/session` is the session slice: the files marked `vm || wasm` run in Chrome too. One file is marked `vm` and is not
selected there: `conformance_test.dart` reads the spec checkout through `dart:io`. One test of a `vm || wasm` file is VM-only: in `handshake_test.dart`, the one that needs a
REFRESH to reach the server in the same turn the authentication hold ends. The order of those two continuations differs
between the VM and dart2wasm; the property behind it, that such a frame is answered and never lost, is a test on both.

The browser target is dart2wasm only. **dart2js is unsupported for 1.0** (owner decision, 2026-12-06): its `int`
is a double and cannot hold the 64-bit and wider kinds, and no dart2js build is a supported mode. The runtime, WebSocket and
browser WebTransport libraries still compile with dart2js, because Flutter's web build also builds the dart2js fallback of a `--wasm` build (CI compiles
`Scripts/js_compile_check.dart`); a JavaScript run is refused at run time. The serialization library's
`ensureExactIntegers()` guard is how this package meets OT-WIRE-701: every reader and writer calls it when it is
created, and where `int` is not exact it throws a clear `UnsupportedError` before any value is read or written. Two
Chrome tests check it (`dart test -p chrome test/dart2js_refusal_test.dart` in `packages/open_transport`,
`test/generated_dart2js_refusal_test.dart` in `packages/open_transport_generator`).

GitHub Actions are disabled by the owner for now; every gate runs locally. Licence: MIT.
