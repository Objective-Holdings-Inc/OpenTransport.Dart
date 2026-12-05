# Changelog

## 0.1.0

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
