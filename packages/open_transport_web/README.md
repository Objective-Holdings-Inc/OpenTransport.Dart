# open_transport_web

The browser WebTransport binding of `DuplexSession`. The first
`createBidirectionalStream` is the control stream. Datagrams and server-opened
streams are refused (OT-SES-020). The native FFI binding,
`open_transport_native`, is not published yet (native WebTransport is not done).

Certificate hashes pin the leaf. The browser cannot skip name and chain checks,
cannot set CONNECT headers, and cannot choose SNI apart from the URL host.

The browser target is dart2wasm only; dart2js is unsupported for 1.0 (see
`package:open_transport`).

## Connect

```dart
connectBrowserSession(
  url: browserBaseAddress(configured: pageConfig.openTransportBaseAddress),
  codec: SessionCodecKind.messagePack,
  serverCertificateHashes: [hash],
)
```

The connect `Uri` is the only address this package uses. `browserBaseAddress`
takes it from the first source that is set:

1. `explicit`, a `Uri`.
2. `OT_BASE_ADDRESS`, the `--dart-define=OT_BASE_ADDRESS=<uri>` the page was
   built with (a page has no process environment). It overrides the value in 3.
3. `configured`, the value of `OpenTransport:BaseAddress` that the host page
   passes in as a plain string.

A `--dart-define` is fixed when the page is built. A page that learns its
address at run time (a session, a deployment) passes it as `explicit` or
`configured`. The `injected` parameter of `browserBaseAddress` is the define
and exists only so a test can give another value; a page never passes it.

When none is set it throws `BaseAddressException` naming all three: this package
chooses no default host and no default port, and it never derives the address
from the page's own origin (`Uri.base`, `window.location`); the host page
injects it. An empty or whitespace-only string is not set. A value that is set is
judged by one rule (scheme `https` or `wss`, `ws` only for a loopback host, a
host, no userinfo, query, fragment or port 0, no control character) and a
refusal names its source and never shows the value. This package has no
`dart:io`.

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
| Safari | No `WebTransport` in the page | `connectBrowserSession` throws. The WebSocket fallback is `package:open_transport_websocket` (it has a browser port). |

## Conformance

The tests are in the repository (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart>), not in the pub.dev archive.

The live Chrome test does not build the server. Build the Notes sample in
[OpenTransport.NET](https://github.com/Objective-Holdings-Inc/OpenTransport.NET) (`--serve`), then inject `OT_BASE_ADDRESS` and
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

## License

`open_transport_web` is **source-available** under the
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
