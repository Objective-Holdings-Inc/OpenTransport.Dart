# Changelog

## 0.2.0

- `IoWebSocketPort` no longer swallows unexpected defects (`on Object`) in `_pumpPongs` and `_answerClose` while keeping teardown in `finally` (issue 136), and times both data frames and pongs under OT-SES-943 (30 s from write start, aborting the transport without a close frame and reporting `overloaded`) rather than the 2 s OT-SES-942 close bound (issue 137). A stalled frame write whose `flush()` resolves after the transport was already destroyed now fails with `WebSocketSendFailed` instead of reporting sent. When the OT-SES-940 silence timer expires while a frame write is in flight, the silence close is deferred until the write is taken (close frame with no status code, `going-away`, abandoning unstarted queued frames) or the 30 s write bound aborts `overloaded` (including at a `t = 30 s` tie), whichever comes first, without overwriting a peer close, malformed, oversized, text, or refused binary event (`IoWebSocketPort` delivers events synchronously so each frame is judged before deferred silence can fire). An inbound message that has not arrived whole 30 s after its first byte also ends the connection through OT-SES-940 regardless of interleaved pings, pongs, or wall-clock steps (both silence and incomplete-message deadlines are scheduled directly on `SessionClock` rather than subtracting `utcNow`, and re-arming schedules the replacement timer before cancelling the previous one).
- A close frame with the code 1000 and an empty reason is the session reported closed `going-away`, as a connection that ends with no close code is (OT-SES-242); it was `protocol-violation`. Only 1000 with the reason `done` is a `done` close (issue 123).
- The ids that wait for the answer to a `RESET` are bounded (OT-SES-923, issue 121): a client that resets an operation stream whose peer direction has not ended releases the stream and every buffer of it at once and keeps the number alone, until it reads the answer or the peer's terminal frame; the frames of such an id are discarded. At most 1,024 ids wait, a fixed number with no option: the `RESET` that would make the 1,025th is not sent and the session closes `overloaded` instead. A `RESET` that answers, and one sent after the peer's terminal frame, holds no id. A stream that is over (both directions ended) is reset all the same when the caller resets it (OT-SES-342 at the pin: the client resets the stream it refuses; before, nothing was sent), and that `RESET` holds no id either; the peer drops it (OT-SES-922). The scenarios `ws-client-reset-awaiting-answer-cap-closes-overloaded` and `ws-client-reset-after-the-terminal-frame-of-an-open-record-holds-no-id` (spec 76b8cef, which withdrew `ws-client-reset-after-the-terminal-frame-holds-no-id`) are walked in `websocket_reset_cap_test.dart` (VM and `dart2wasm`). This binding has no server half (it opens streams and accepts none), so the four scenarios whose subject is a server (`ws-reset-awaiting-answer-cap-closes-overloaded`, `ws-reset-answer-frees-a-place-in-the-count`, `ws-reset-answers-do-not-accumulate`, `ws-reset-that-answers-holds-no-id`) have no code here to judge, nor have the other server scenarios of `websocket.json`: per owner decision Q5 on 2026-12-17, confirmed 2026-12-18 (issue 128), "Option 2: client only" — the WebSocket binding is client-only for `beta.1`, the server half and the 22 server-subject scenarios are deferred to `next-version`, issue 128 stays open as the record, and `websocket_scenarios_test.dart` classifies every scenario of the spec as walked or out of scope. The scenario `ws-close-answered-while-a-frame-write-is-held` (OT-SES-942) is walked now in `io_port_test.dart`; on the VM, `connectWebSocketSession`'s `clock` times the fixed 2 s close bound of `IoWebSocketPort`, unstarted queued frames and pongs behind a stalled write are abandoned once closing begins or the connection is destroyed, a stalled local close does not arm a second 2 s wait after destroying the channel, and the channel input subscription is cancelled on finish.
- `refusal` of the stream (`DuplexStream`, issue 98 review): the code of a frame the binding refused itself (`too-large`, `frame-error` for a frame after the peer's terminal frame, `overloaded`); `peerReset` stays the peer's reset only.
- `loseConnection` (the `LostConnection` of `open_transport`, OT-SES-264): closes the socket with no status code and reports `going-away`; the silence check of OT-SES-940 does the same. A `RESET` for an id that the client opened and holds no stream for (the stream is over, or was reset and answered) is dropped: not answered, the code of the stream does not change, the session goes on (OT-SES-922); a `RESET` for an id that was never opened still closes the session `protocol-violation`, and so does any other frame for an id that is over.
- Every frame the connection holds, received or to send, is charged to the 16 MiB session budget at its payload plus 64 bytes
  (OT-SES-930), not the length of the message that carried it, so a peer that sends many frames of one byte is bounded in objects as well as in bytes
  (issue 101). The payload is that of the frame, without its type and length bytes: four frames of 4 MiB minus 64 bytes fill the 16 MiB exactly, and a frame of
  one byte more passes it. A release of more than is held is a defect of this binding and throws an `Error` that no writer treats as a closed stream.
- `whenPeerReset` of the stream (`DuplexStream`, issue 98): completes with the code when a `RESET` of the peer arrives, also after the peer's `END`; a finish never completes it.
- First publication on pub.dev (`0.2.0-beta.N`, then `0.2.0`), with the `open_transport` of the same release (it
  depends on that release up to, not including, the next patch: the published packages move in lockstep). The archive holds `lib`, the README, the CHANGELOG and the
  LICENSE; the tests, the recorded frame and the C# loopback host stay in the repository.

## 0.1.0

- Evidence for issues 21, 23 and 24, no product code changed: an anonymous session, a refresh refused with a
  `PROBLEM` and a `4008 internal-error` close during a refresh are tested on the fallback binding and, with
  `OPENTRANSPORT_NET`, against the OpenTransport.NET host. The MW frame v3 refusal test sends a whole MW frame
  v3 in its real byte order (`4D 57`; recorded from the old mux's writer by issue 51, below).

- The MW frame v3 refusal test (issue 51) reads a recorded frame, `test/captures/mw-frame-v3-unary-request.hex`: the
  bytes the previous format's own writer produces, with their provenance and evidence labels in
  `test/captures/README.md`. No product code changed.

- The browser port (issue 66): in a page `connectWebSocketSession` opens the browser `WebSocket` (`package:web`)
  and binds it through `BrowserWebSocketPort`, the same session binding as the native client. The page never sees a
  ping, so the 30 s silence close is not armed; a close the page reads as 1005 or 1006 is a close with no status
  code (`going-away`); `close` with no code calls `close()` with no arguments; a refused upgrade throws
  `WebSocketConnectException` with no status. `send` does not wait on `bufferedAmount` (documented in the README).

- Hardening from the PR 67 reviews (issues 68, 69, 70). A peer `RESET` on a stream whose peer direction had not ended gives the bytes the stream held back to
  the session budget; when the peer's terminal frame is already queued (a `PROBLEM` before `RESET` `cancel`,
  OT-SES-332, or before `RESET` `too-large`, OT-SES-340), the queue is kept and reads drain it, so the `PROBLEM` is
  read first. A server-to-client frame above the message limit resets its operation stream `too-large` (section
  12) instead of closing the session. The answer to a peer close echoes only a code an endpoint may send (RFC 6455
  section 7.4): 1005, 1006, 1015 and codes outside 1000 to 1003, 1007 to 1014 and 3000 to 4999 are answered with no
  status code. Bytes queued to send now count toward `SessionLimits.sessionBufferedBytes` until the port took them,
  so the budget matches its documentation (received and queued to send); past it the session closes `overloaded`.
  `connectWebSocketSession` throws `WebSocketConnectException` (no status) for a connection, TLS or HTTP failure
  instead of letting `SocketException` or `HandshakeException` escape; `connectTimeout` bounds the whole upgrade,
  taking over the socket included; the HTTP client is closed on every path. The library exports only its API
  (`connectWebSocketSession`, `bindWebSocketSession`, the port seam, `WebSocketConnectException`,
  `WebSocketRefusal`); the RFC 6455 reader and writer and the upgrade judgement are internal.
  `WebSocketPort.send` documents that it also completes when the port itself ended the connection while it waited.

- The WebSocket fallback of the session (issue 38), the binding of OT-SES-900 to OT-SES-941.
  - `connectWebSocketSession` upgrades over `dart:io` to an injected `ws` or `wss` URL. Its upgrade carries
    no credential and no `Origin`. An answer other than 101 throws `WebSocketConnectException` with the status
    (400, 403, 404 or 503 are named by `WebSocketRefusal`).
  - `bindWebSocketSession` binds a `DuplexSession` over any `WebSocketPort`. Every message is the shortest
    varint stream id and one frame; ids are taken in `OPEN` order; `RESET` follows OT-SES-920; the buffers
    are capped per stream and per session.
  - The client answers pings with pongs, and a ping or a pong counts as received for the 30 s silence close.
    That close sends a close frame with no status code and reports `going-away`.
  - The MW frame v3 mux (magic `0x574D`) is not spoken: such a message closes the session
    `protocol-violation`.
  - The browser port is issue 66; its API limits are in the README.
  - At most one pong waits for the transport; a ping flood is answered once, with the latest payload.
  - `WebSocketPort.send` fails only with `WebSocketSendFailed`. A `RESET` the session writes itself
    (an answer, a frame-error or overloaded reset) never leaves a failing future unobserved: a failed send
    marks the connection lost, and the port's close sets the close code. The native port maps a socket or
    TLS error (`IOException`) and a closed sink to that failure.
