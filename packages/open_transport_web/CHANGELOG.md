# Changelog

## 0.2.0

- `BrowserStreamResetException` (new public type; owner decision 2026-12-14: "Yes, add it (Recommended)"; security re-read of Dart PR 119, finding S-2; OT-SES-201): the JavaScript wrapper throws it from `write` when a `WebTransportError` names a stream code (the peer's `STOP_SENDING`), and the stream records the peer's reset as a read that meets it does, so a control write that fails because the server stopped the stream is a `protocol-violation` for the session client and no lost connection. Any other failure of a write is that failure. Not proven on the VM: that a real browser's `writer.write` rejects with a `WebTransportError` that carries the code. A page in Chrome would show it only against a server that sends `STOP_SENDING` on the control stream, and then only on a write that comes after the stop (a write that resolved before it does not fail, and `finishWriter` does not translate), with a code of the WebTransport application range (an HTTP/3 code outside it gives no `streamErrorCode`, so that case stays a lost connection); no live scenario sends it yet. A reset that this side made (the writer rejects with the reset it stored) is thrown as the exception too and is not recorded as the peer's.
- Known limitation, accepted by the owner (issue 118; owner decision 2026-12-14: "Accept: loud + documented (Recommended)"): the session closes that the browser binding starts by itself (a datagram or a stream that the server opened, a control frame it refuses) have no caller to report to, so a failure of the teardown of a stream there is an uncaught error of the zone, visible in the console, never swallowed. The `close` of `DuplexSession` that an application calls reports it to the caller. Nothing is deferred: the failure needs a browser that rejects with an error other than a `WebTransportError` or an `AbortError`, which the WHATWG streams specification does not allow for a stream of a transport.
- Failures of a close are no longer lost (the security re-read of issue 98): `reset` aborts the writer and cancels the reader together, so one failing never leaves the other undone, and reports a single failure as itself and two together (a `ParallelWaitError`); a stream opened as the session closes is ended the same way; `close` waits for the teardown of the streams and fails with what it cannot do, one failure as itself and several together (the session is closed all the same; `DuplexSession.close` says so); and a read that fails with something other than the transport ending the stream reaches its reader, where it spun and hung. Only a `WebTransportError` or an `AbortError` counts as the transport having ended a stream. New tests: a fake browser (the four cases above). Not proven on the VM: that the JavaScript wrappers (`web_js.dart`) classify a real error that way, which a page in Chrome shows (the live test; its handshake, call and close run without an exception).
- `refusal` of the stream (`DuplexStream`, issue 98 review): the code of a frame the binding refused itself (too large, a stream that ends in the middle of a frame); `peerReset` is the peer's reset only, and `reset` no longer sets it (they also reported those refusals and the reset the caller asked for).
- The browser test that waits for the finalizer of a dropped session waits for its effect (the closed transport) and not for the finalizer of an unrelated probe object, which failed once under load (a test change outside issue 103, named here).
- `loseConnection` (the `LostConnection` of `open_transport`, OT-SES-264): closes the browser transport with code 0 and no reason, which the peer reads as `going-away` and which writes no session close code, and reports `going-away`.
- `whenPeerReset` of the stream (`DuplexStream`, issue 98): completes with the code when a read meets the peer's reset; a finish and this side's own reset never complete it.
- First publication on pub.dev (`0.2.0-beta.N`, then `0.2.0`), with the `open_transport` of the same release (it
  depends on that release up to, not including, the next patch: the published packages move in lockstep). The archive holds `lib`, the README, the CHANGELOG and the
  LICENSE; the tests, which include the live Chrome test that needs a host, stay in the repository.

## 0.1.0

- `browserBaseAddress` takes the connect address from an explicit `Uri`, else the `--dart-define=OT_BASE_ADDRESS=`
  the page was built with, else the configuration value `OpenTransport:BaseAddress` the host page passes in, and
  throws `BaseAddressException` naming the three when none is set. It never derives the address from the page's
  origin; the define is fixed at build time, so a page that learns its address at run time passes `explicit` or
  `configured`. The rule of `BaseAddress` judges the value. The README example no longer reads `Platform.environment` (this package has no `dart:io`).

- Browser WebTransport binding of `DuplexSession`: the first
  `createBidirectionalStream` is the control stream, session `close` maps an
  OT-SES-240 code as far as the browser API allows, and datagrams are empty
  (OT-SES-020). Stream `reset` cancels the reader as well as aborting the
  writer. Remaining browser gaps are in the package README.
