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

## Build

`hook/build.dart` compiles `native/` for the host. Linux x86_64 is the platform
this package is exercised on. Android, iOS, Windows and macOS stay in the
hook's target list and are not verified here. No prebuilt binary is shipped.

## Conformance

The live test does not build the server. Build the Notes sample in
OpenTransport.NET (`--serve`), then point `OT_NOTES_HOST` at that dll.

Without `OT_NATIVE_CONFORMANCE=1` the test skips and names this command. With
the variable set, a missing `dotnet` or dll fails the test.

```text
OT_NATIVE_CONFORMANCE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> \
  dart test test/conformance_test.dart
```

`test/handle_accounting_test.dart` loads the same native core. Run it in its
own `dart test` process. The fake adapter tests do not load the core:

```text
dart test test/native_duplex_test.dart
```
