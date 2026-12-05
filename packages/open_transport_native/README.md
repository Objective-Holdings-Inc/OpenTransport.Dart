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

`hook/build.dart` compiles `native/` for the host. Linux x86_64 is the platform
this package is exercised on. Android, iOS, Windows and macOS stay in the
hook's target list and are not verified here. No prebuilt binary is shipped.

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

CI runs none of this package's tests (`.github/workflows/ci.yml` has no step
for it), and does not build the Rust core. Every proof here is a local run. The fake adapter tests do
not load the core:

```text
dart test test/native_duplex_test.dart
```
