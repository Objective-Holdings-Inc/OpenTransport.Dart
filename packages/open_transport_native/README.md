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

Before a WebTransport session is established (before HTTP/3 `CONNECT` succeeds
and before any `HELLO` or application frame is sent), the Rust core retries
strictly when the peer aborts the initial HTTP/3 `CONNECT` stream with
`H3_SETTINGS_ERROR` (`0x109` / 265): on `RESET_STREAM` while awaiting the
`CONNECT` response, or on `STOP_SENDING` while the `CONNECT` request is still
being written (once the request write completes, only `RESET_STREAM` triggers
retry). It makes at most 3 total attempts (2 retries) with 25 ms then 75 ms
backoff, strictly bounded by `connectTimeout` and dropping each failed QUIC
connection cleanly before retrying. Connection-level `CONNECTION_CLOSE`
(including `0x109`), non-265 errors, HTTP rejections, post-session failures,
and timeouts are never retried.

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

`hook/build.dart` compiles `native/` with `native_toolchain_rust` (`>=1.2.0`) when a Dart or Flutter build asks for
the native assets.

### Publish policy

**Build from source; no prebuilt binaries.** `open_transport_native` currently carries `publish_to: none`
(`docs/release.md`). Both while unpublished and if published to pub.dev, this package ships source only and does not
commit or bundle prebuilt native libraries in the package archive. Every consumer and CI build compiles `native/`
through `hook/build.dart`, so a build requires:

- `rustup` with the toolchain and targets pinned in `native/rust-toolchain.toml` (or an exact-version `cargo` and
  `rustc` on `PATH` matching `native/rust-toolchain.toml`, which `native_toolchain_rust >= 1.2.0` accepts without
  `rustup`), and
- a C compiler and platform SDK for the target (`ring` compiles C and assembly through `cc`).

Any future published archive or binary distribution must carry `native/THIRD-PARTY-NOTICES.txt` (generated and checked
against `native/Cargo.lock` by `dart run tool/rust_notices.dart --check`).

### Platform status

What this repository shows for each platform:

| Platform | Rust target | State |
| --- | --- | --- |
| Linux x86_64 | `x86_64-unknown-linux-gnu` | built by the hook, `dart test` and `cargo test` locally; a CI job for it is configured (GitHub Actions are off until the owner switches them on) |
| Linux aarch64 | `aarch64-unknown-linux-gnu` | in the target list; not built here |
| macOS | `aarch64-apple-darwin`, `x86_64-apple-darwin` | both targets built by `hook/build.dart` (dynamic `.dylib` and static `.a`) on macOS arm64 with Xcode; offline `dart test` (fake adapter, base address, handle/finalizer/isolate-restart accounting) and `cargo test` passed on `aarch64-apple-darwin` (`x86_64-apple-darwin` not executed on Intel hardware here; live `conformance_test.dart` needs `OT_NOTES_HOST` built from OpenTransport.NET) |
| Windows | `x86_64-pc-windows-msvc`, `aarch64-pc-windows-msvc` | in the target list; not built here (the Dart packages run on a hosted Windows runner, the native hook does not). `x86_64` uses the MSVC C compiler (Visual Studio Build Tools); `ring` forces `clang` for `aarch64` (`ring`'s `build.rs`) |
| Android | `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android` | in the target list; not built here. The Android NDK supplies the C compiler and the linker |
| iOS | `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `x86_64-apple-ios` | all three targets built by `hook/build.dart` (dynamic `.dylib` and static `.a`) on macOS arm64 with Xcode (`iphoneos` and `iphonesimulator` SDKs); not executed on an iOS device or simulator here |

A row that says "not built here" is not a claim that the package works there: nothing of it was run on that platform.

### Per-platform toolchains

- **macOS and iOS (Xcode)**: Xcode (or Apple Command Line Tools for macOS only) supplies `clang` and the Apple SDKs
  via `xcrun`. `native/Cargo.toml` builds both `cdylib` (`.dylib`) and `staticlib` (`.a`), and `hook/build.dart`
  selects whichever `link_mode_preference` asks for. The Apple Rust targets pinned in `native/rust-toolchain.toml` are:
  - `aarch64-apple-darwin` and `x86_64-apple-darwin` (`macosx` SDK)
  - `aarch64-apple-ios` (`iphoneos` SDK, iOS device)
  - `aarch64-apple-ios-sim` (`iphonesimulator` SDK, Apple silicon simulator)
  - `x86_64-apple-ios` (`iphonesimulator` SDK, Intel simulator)
- **Android (NDK)**: Android NDK r27 or later (`native_toolchain_rust` checks for API 35 wrappers). From the NDK
  compiler directory `<ndk>/toolchains/llvm/prebuilt/<host-tag>/bin/` handed to the hook, `native_toolchain_rust`
  invokes `<ndk-triple><api>-clang`, `<ndk-triple><api>-clang++`, and `llvm-ranlib`, using:
  - `aarch64-linux-android<api>-clang` for `aarch64-linux-android`
  - `armv7a-linux-androideabi<api>-clang` (with sysroot include `arm-linux-androideabi`) for `armv7-linux-androideabi`
  - `x86_64-linux-android<api>-clang` for `x86_64-linux-android`
  On `aarch64-linux-android` and `x86_64-linux-android`, `native_toolchain_rust` automatically adds
  `-Wl,-z,max-page-size=16384` for 16 KB page-size alignment unless custom `RUSTFLAGS` are configured.
- **Windows (long paths)**: `ring`'s C and assembly build paths under `.dart_tool/hooks_runner/...` can exceed
  Windows's legacy `MAX_PATH` limit in deep checkouts. Keep the checkout in a short directory or set `CARGO_TARGET_DIR`
  to a short path (`native_toolchain_rust >= 1.1.0` honors `CARGO_TARGET_DIR`), and enable Windows long-path support.

### Verifying the build hook

`tool/verify_hook.dart` runs `hook/build.dart` directly with an explicit allow-listed environment (no wildcard
`CARGO_*` or secret tokens), unconditionally setting `CARGO_TARGET_DIR` to `.dart_tool/verify_hook/target/` (never
`/tmp`), draining child output concurrently into bounded tail buffers with a deadline (default 15 minutes), and
redacting `[CONFIG]` blocks, sensitive env dump lines, and proxy credentials before echoing failure output. If the
parent hook exits normally and an orphan descendant holds stdout/stderr open past the deadline, stream subscriptions
are cancelled and the script fails non-zero without signalling the exited root PID (so that orphan descendant may
survive). It fails non-zero unless the hook succeeds and emits a non-empty regular file (not a symlink) whose resolved
path lies strictly inside `<resolvedTargetDir>/<triple>/release/` matching the requested link mode:

```text
cd packages/open_transport_native
dart tool/verify_hook.dart                                 # current host target
dart tool/verify_hook.dart --apple --link-mode=both        # macOS + iOS (dynamic and static) on macOS with Xcode
```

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
own `dart test` process. It passes `0x1` as every pointer the core reads,
binds finalizer tokens that are released or dropped (the token count shows that
a dropped token was finalized and a released one was not freed twice), spawns
child isolates that initialize the core and exit to verify that the
process-wide runtime survives isolate restarts, and binds a finalizer token to
handle `0` in a child isolate that exits without releasing it to verify
`otTokenCount()` returns to the baseline via `FfiNativeTransport.lifetime`.
Live `ot_init` orphan-handle reaping (an isolate exiting while owning a live
session or stream handle) is currently untested: offline tests hold no live
handle, and `conformance_test.dart` tests GC finalization of a dropped session
only, not `ot_init` port probing.

CI (Linux, when Actions are on) runs the offline tests below and `cargo test`; it builds the Rust core
for them. The live test is a local run only. The fake adapter tests do not load the core:

```text
dart test test/native_duplex_test.dart
```
