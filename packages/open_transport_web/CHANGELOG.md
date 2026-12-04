# Changelog

## 0.1.0

- Browser WebTransport binding of `DuplexSession`: the first
  `createBidirectionalStream` is the control stream, session `close` maps an
  OT-SES-240 code as far as the browser API allows, and datagrams are empty
  (OT-SES-020). Stream `reset` cancels the reader as well as aborting the
  writer. Remaining browser gaps are in the package README.
