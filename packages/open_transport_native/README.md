# open_transport_native

The WebTransport binding of `DuplexSession`. A Rust QUIC core speaks HTTP/3, and
the Dart adapter is the session layer's transport.

Datagrams and server-opened streams are refused. Certificate hashes pin the
leaf. `dangerousAllowAnyCertificate` skips name and chain checks, is off by
default, and is only for tests. Pinning does not check the 14-day certificate
window.

`DRAIN` capsules are skipped. An unknown `CONNECT` capsule larger than 2048
bytes is refused. Structured-field parameters on the protocol header are
refused.

## Connect

```dart
final session = await connectNativeSession(
  url: nativeBaseAddress(configured: config['OpenTransport:BaseAddress']),
  codec: SessionCodecKind.messagePack,
);
```

The connect `Uri` is the only address this package uses. `nativeBaseAddress`
takes it from the first source that is set:

1. `explicit`, a `Uri`.
2. `OT_BASE_ADDRESS`, an environment variable holding a URI string (read from
   `Platform.environment`, or from the `environment` map you pass). It overrides
   the value in 3.
3. `configured`, the value of `OpenTransport:BaseAddress` that the host passes
   in as a plain string.

When none is set it throws `BaseAddressException` naming all three: this package
chooses no default host and no default port. An empty or whitespace-only string
is not set. A value that is set is judged by one rule (scheme `https` or `wss`,
`ws` only for a loopback host, a host, no userinfo, query, fragment or port 0,
no control character, a trailing newline included); a refusal names its source,
never shows the value, and the next source is not tried. `connectNativeSession`
takes `https` only today and refuses the rest itself. Nothing is cached, so two clients in one process can use two addresses.
A server a test starts reports the port it was bound to; pass that URI in.

## Handle lifetime

A session and each of its streams carry a `NativeFinalizer`. A session dropped
without `close` is released when it is collected. An explicit close detaches
the finalizer first, so a handle is never released twice. Closing a session
releases its streams in the core; `reset` on a stream frees it once, and does
nothing after its session closed.

A session or stream with a native call in flight is not released by garbage
collection: the pending call keeps it reachable. A session client's
control-stream read loop after the handshake is such a call, so a client that
is dropped without `dispose` and `close` keeps its native session. Close it.

The finalizer token (one `i64` holding the handle) is allocated by the core
(`ot_token_new`) and freed by the core, by the finalizer or by `ot_token_free`
after an explicit close, so one allocator owns it on every platform.
`ot_token_count` reports the live tokens. Windows is not exercised here.

The core refuses null with a positive length and any address below `0x1000`
(which includes `0x1`) before it reads a pointer. For text, `0x1` is an error,
not "no value": issue 37 asked for `None`, and a refusal is stricter. Handles are table ids, never
pointers, and the table never reuses an id: a call on a released handle fails
or does nothing.

## Build

`hook/build.dart` compiles `native/` with `native_toolchain_rust` when a Dart or Flutter build asks for the native
assets. **No prebuilt binary is shipped and none is promised**: every build here is from source, so a build needs
`rustup` (the toolchain and the targets that `native/rust-toolchain.toml` pins) and a C compiler for the target
(the `ring` crate compiles C and assembly through `cc`). Whether a published package would ship prebuilt binaries or
keep building from source is not decided (issue 22); this README changes when it is.

What this repository shows for each platform:

| Platform | Rust target | State |
| --- | --- | --- |
| Linux x86_64 | `x86_64-unknown-linux-gnu` | built by the hook, `dart test` and `cargo test` locally; a CI job for it is configured (GitHub Actions are off until the owner switches them on) |
| Linux aarch64 | `aarch64-unknown-linux-gnu` | in the target list; not built here |
| macOS | `aarch64-apple-darwin`, `x86_64-apple-darwin` | in the target list; not built here, and what a build needs there is not checked here |
| Windows | `x86_64-pc-windows-msvc`, `aarch64-pc-windows-msvc` | in the target list; not built here (the Dart packages run on a hosted Windows runner, the native hook does not). `x86_64` uses the MSVC C compiler (Visual Studio Build Tools); `ring` forces `clang` for `aarch64` (`ring`'s `build.rs`) |
| Android | `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android` | in the target list; not built here. The Android NDK supplies the C compiler and the linker |
| iOS | `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `x86_64-apple-ios` | in the target list; not built here, and what a build needs there is not checked here |

A row that says "not built here" is not a claim that the package works there: nothing of it was run on that platform.

Two notes for a development server on the same machine as the client:

- On an Android emulator the machine it runs on is not reached by the loopback names but by the address that the
  emulator gives it (the Android documentation names it). `connectNativeSession` takes a `connectHost` that is dialled
  instead of the host of the URL, while the URL's host stays the name the certificate is checked against. Nothing here
  was run on an emulator.
- Windows does not resolve the loopback names that end in the reserved development suffix. When the operating system's
  resolver finds nothing for such a name, the core dials loopback, IPv4 first and then IPv6 (the resolver fallback in
  `native/src/session.rs`, covered by a Rust unit test). A name that the resolver does answer keeps its answer.

## Conformance

The live test does not build the server. Build the Notes sample in
OpenTransport.NET (`--serve`), then point `OT_NOTES_HOST` at that dll.

Without `OT_NATIVE_CONFORMANCE=1` the tests skip and name this command. A run
that skipped them is not a pass for this package. With the variable set, a
missing `dotnet` or dll fails the test. The second live test drops a session
without `close`, forces a collection, and checks that the handle count returns
to the baseline; it also checks that closing a session frees its streams.

```text
OT_NATIVE_CONFORMANCE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> \
  dart test test/conformance_test.dart
```

`test/handle_accounting_test.dart` loads the same native core. Run it in its
own `dart test` process. It passes `0x1` as every pointer the core reads, and
binds finalizer tokens that are released or dropped; the token count shows that
a dropped token was finalized and a released one was not freed twice. These
tokens hold no live handle: only the live test shows a finalizer releasing a
real session.

CI (Linux, when Actions are on) runs the offline tests below and `cargo test`; it builds the Rust core
for them. The live test is a local run only. The fake adapter tests do not load the core:

```text
dart test test/native_duplex_test.dart
```

## License

`open_transport_native` is **source-available** under the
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
