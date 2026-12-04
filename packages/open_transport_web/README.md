# open_transport_web

The browser WebTransport binding of `DuplexSession`. The first
`createBidirectionalStream` is the control stream. Datagrams and server-opened
streams are refused (OT-SES-020). The native FFI binding is
`package:open_transport_native`.

Certificate hashes pin the leaf. The browser cannot skip name and chain checks,
cannot set CONNECT headers, and cannot choose SNI apart from the URL host.

## Connect

```text
connectBrowserSession(
  url: Uri.parse(Platform.environment['OT_BASE_ADDRESS']!),
  codec: SessionCodecKind.messagePack,
  serverCertificateHashes: [hash],
)
```

The connect URI is the only address. Inject it as `OT_BASE_ADDRESS` (a URI
string). A missing value fails closed: this package does not invent a host or
port.

## Browser API gaps

These are remaining limits of the browser `WebTransport` API. They are not
silent defaults.

| Need | Browser API | What this package does |
| --- | --- | --- |
| Session close code (OT-SES-240) | `WebTransport.close({closeCode, reason})` and `closed` → `{closeCode, reason}` | Sends `code.wire` and the code's name. Maps a peer close the way the C# binding does: `0` with an empty reason is `going-away`; a table code whose reason is that code's name maps to the code; anything else is `protocol-violation`. If `closed` rejects with no close info, the session is `going-away` (OT-SES-242). |
| `WT-Available-Protocols` | Chrome/Edge expose `WebTransportOptions.protocols` and `WebTransport.protocol`. `package:web` 1.1.x does not declare them. | Set and read through JS properties. A missing or unoffered answer closes `protocol-violation`. Firefox/Safari support is whatever that browser ships. |
| CONNECT headers, `connectHost`, `dangerousAllowAnyCertificate` | Not on the constructor | Refused before `WebTransport` is constructed. Loopback tests pin the leaf with `serverCertificateHashes`. The page `Origin` is the one the browser sends. |
| QUIC PING / idle (OT-SES-021) | No client PING API | `idleTimeout` and `keepAliveInterval` are refused unless they are whole milliseconds inside OT-SES-021, then ignored. The server keep-alive keeps the path. |
| Stream reset (OT-SES-500) | `WritableStream.abort` / `ReadableStream.cancel` with `WebTransportError.streamErrorCode` (0–255) | `reset` aborts the writer and cancels the reader with the application code. `finish` is send-FIN only, so a later read can still complete. |
| `cancelRead` of one in-flight chunk | `ReadableStreamDefaultReader.read` cannot be aborted by itself | Completes the Dart waiter with null and keeps the stream. Bytes that arrive afterward stay in the frame buffer for the next `read`. |
| Dropped Dart session | No `NativeFinalizer` on JS objects | `dart:core` `Finalizer` calls `WebTransport.close` with no session code (`going-away`). Package C owns native FFI finalizers. `close` is still required; GC is a last resort. |
| Safari | No `WebTransport` in the page | `connectBrowserSession` throws. The WebSocket fallback is package D. |

## Conformance

The live Chrome test does not build the server. Build the Notes sample in
OpenTransport.NET (`--serve`), then inject `OT_BASE_ADDRESS` and
`OT_CERT_SHA256`. Notes allows Origin `https://app.example` only. A `dart test
-p chrome` page originates from the test server, and the browser will not send
another Origin, so that host 403s the CONNECT. The test skips and names this
when the injected address is missing or the page origin is not allowed.

Without `OT_BROWSER_LIVE=1` the VM driver skips and names the command. With the
variable set, a missing `dotnet`, dll, or Chrome fails the driver.

```text
OT_BROWSER_LIVE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> \
  dart test test/live_driver_test.dart
```

The fake adapter tests do not open a browser:

```text
dart test test/browser_duplex_test.dart
```
