# open_transport_websocket

The WebSocket fallback of an OpenTransport session (`spec/session.md` section 11), for networks that block
UDP. One WebSocket carries every stream of the session. Each binary message is a stream id (a QUIC varint in
its shortest form) and exactly one session frame (OT-SES-900). There is no other framing and no magic prefix.
A message in any other form closes the session `protocol-violation`.

## Connect

```dart
final transport = await connectWebSocketSession(
  url: BaseAddress.resolve(
    environment: Platform.environment[BaseAddress.environmentName],
  ).resolve('/desk-ws'),
  codec: SessionCodecKind.messagePack,
);
final client = SessionClient(
  transport: transport,
  options: SessionClientOptions(catalogVersion: '2.1'),
  tokens: (forceRefresh) => tokenSource.next(forceRefresh),
);
await client.handshake();
```

The `ws` or `wss` URL of `/<mount>-ws` is the only address this package uses. It is injected, and there is no
default host or port. `BaseAddress` judges it: `ws` is allowed only to a loopback host, and a query, a
fragment, userinfo or port 0 is refused. The upgrade offers the protocol token of the codec in
`Sec-WebSocket-Protocol` (OT-SES-010). It carries no credential, no cookie and no `Origin` (OT-SES-012,
OT-SES-013). The credential travels only in `AUTHENTICATE`.

## Refusals

A server answers a refused upgrade with a status and no body (OT-SES-005). Any answer other than 101 throws
`WebSocketConnectException`, whose `status` is that status. Its `refusal` names the refusal:

| Status | `WebSocketRefusal` | Why |
| --- | --- | --- |
| 400 | `malformed` | a query, no supported protocol token, or a credential carrier |
| 403 | `origin` | an `Origin` the server does not allow |
| 404 | `path` | the path is not `/<mount>-ws` |
| 503 | `unavailable` | the server is at its session cap or drains; try again later with backoff |

A 101 is checked as RFC 6455 section 4.1 requires: `Upgrade`, `Connection`, `Sec-WebSocket-Accept`, and no
extension. A 101 that names no protocol token, or one the client did not offer, is closed
`protocol-violation`.

## Streams

The control stream is id 0. An operation stream takes the next id (1, 2, ...) at its first write, so the
`OPEN` frames go out in id order (OT-SES-901). A direction ends with its terminal frame, `END` or `PROBLEM`;
`finish` sends nothing (OT-SES-910). `reset` sends `RESET` and discards the frames of that id until the
answer comes. A peer `RESET` is answered with `RESET` `cancel` (OT-SES-920).

The receive buffers are capped (OT-SES-930). A stream may hold at most the message limit (4 MiB) and is reset
`overloaded` past it. The control stream may hold at most 16 KiB, and the whole session at most 16 MiB
(`SessionLimits.sessionBufferedBytes`); either one past its cap closes the session `overloaded`.

## Keep-alive and close

The server pings at least every 15 s. The client answers pings with pongs and sends no ping itself (OT-SES-940). At
most one pong waits for the transport: pings that arrive meanwhile are answered once, with the payload of the
most recent (RFC 6455 section 5.5.3), so a peer that floods pings and stops reading holds one pong. Anything
received counts as activity: a message, a ping or a pong. A session that has received nothing for 30 s closes
the connection with a close frame that carries no status code, and reports `going-away`. The `clock` argument times that silence, so a test can advance it.

A session close sends 1000 `done`, or 4001 to 4009 with the code's name as the reason (section 4.7). A peer
close is mapped onto a session close code:

- a close with no status code, or a connection that ends with no close frame, is `going-away`;
- a table code whose reason is that code's name is that code;
- anything else is `protocol-violation`, including 1001 and a 1000 whose reason is not `done`.

## Browser limits

The browser target is dart2wasm only; dart2js is unsupported for 1.0 (see `package:open_transport`).

In a page `connectWebSocketSession` opens the browser `WebSocket` (`package:web`, `binaryType` `arraybuffer`)
and binds it through `BrowserWebSocketPort`, the same session binding as the native client. The browser API
imposes these limits:

| Need | Browser `WebSocket` API | Consequence |
| --- | --- | --- |
| Request headers | None can be set; the browser sends its own `Origin` | Only the protocol tokens go into the upgrade. The server checks the browser's `Origin` against its allow list (OT-SES-012). |
| Ping and pong (OT-SES-940) | The browser answers pings itself and never shows a ping or a pong to the page; there is no ping API | `observesControlFrames` is false, so the 30 s silence close is not armed: a page cannot tell an idle session that the server's pings keep alive from a silent peer. The server's own silence close and TCP still end a dead connection. |
| A close with no status code | `close()` with no arguments sends one. The page reads 1005 for a received close with no status and 1006 for a connection that ended without one | The port reports both as "no status", which is `going-away`; neither is read as a code the table does not hold. |
| The status of a refused upgrade | Hidden: the page gets `error` and a close with 1006 | `connectWebSocketSession` throws `WebSocketConnectException` with a null `status`. |
| Backpressure | Only `bufferedAmount`; `send` never waits | `send` returns once the browser queued the bytes. The port does not judge `bufferedAmount`, so what a page queues to send is not bounded by the session budget. |

## Tests

The tests are in the repository (<https://github.com/Objective-Holdings-Inc/OpenTransport.Dart>), not in the pub.dev archive.

```text
dart test -x live
OPENTRANSPORT_NET=<checkout of https://github.com/Objective-Holdings-Inc/OpenTransport.NET> dart test test/loopback_test.dart
```

`loopback_test.dart` builds `test/host`, a small program around the OpenTransport.NET WebSocket host
(`MapOpenTransportWebSocket`). The build goes into the git-ignored `.dart_tool/websocket_host`. The test
starts the host on loopback port 0, reads the URL the host reports, and stops the host when the test ends.
It covers the handshake and a call, the 404 and 503 refusals, two clients against two hosts at once, a
session that stays idle for 35 s with only pings crossing, an anonymous session (OT-SES-226: a null token, a
401 on one stream, then the operation the catalog marks anonymous), a refused refresh that keeps the session
(OT-SES-255), and a validator that never returns, which closes the session `internal-error` at the refresh
deadline with no `REFRESHED` and no `PROBLEM` (OT-SES-261). Without `OPENTRANSPORT_NET` it skips and names the
command. With the variable set, a missing `dotnet`, a bad checkout or a failed build fails the test. A run that
skipped them is not a pass for this package; CI runs only `dart test -x live`.

## License

`open_transport_websocket` is **source-available** under the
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
