# OpenTransport.Dart

The Dart and Flutter implementation of [OpenTransport](https://github.com/Objective-Holdings-Inc/OpenTransport):
strict, hard-coded serialization (MessagePack and JSON), the session layer of `spec/session.md` over
an abstract duplex transport, and, in later slices, the native binding and the generator output.
Targets the Dart VM and dart2wasm.

Status: **pre-alpha, private**. Nothing is published.

## Layout

| Path | What |
| --- | --- |
| `packages/open_transport` | the runtime package: the IEEE number types, the strict MessagePack and JSON readers and writers, the object, union and `json` tree primitives on both wires, the exact decimal arithmetic (`package:open_transport/open_transport.dart`), and the session layer (`package:open_transport/session.dart`: `HELLO` / `AUTHENTICATE` / `REFRESH`, frame codec, connect checks) over an abstract duplex |
| `packages/open_transport_native` | native WebTransport binding of `DuplexSession` (Rust QUIC core over FFI) |
| `packages/open_transport_web` | browser WebTransport binding of `DuplexSession` |
| `packages/open_transport/test` | unit tests and the shared vector runner (VM and dart2wasm) |
| `DESIGN-LOCK.md` | decisions that change only with the owner's say-so |

The spec, the slot table and the vectors live in the sibling repository `OpenTransport`
(`/repos/OpenTransport` beside this clone). The vector runner finds it through the `OPENTRANSPORT_SPEC`
environment variable or the sibling folder.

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
dart test -p chrome --compiler dart2wasm test/vector_runner_test.dart
```

`CHROME_EXECUTABLE` names the browser when it is not on the path. The runner reports, per file, how many
cases passed, are pending-owner, are out-of-scope and failed; failed must be 0.

A debug build compiled with dart2js is not a correctness target: its `int` is a double and cannot hold the
64-bit and wider kinds, so `ensureExactIntegers()` (called by every reader and writer) refuses to start there.

GitHub Actions are disabled by the owner for now; every gate runs locally. Licence: MIT.
