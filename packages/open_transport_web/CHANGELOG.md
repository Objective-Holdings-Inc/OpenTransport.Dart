# Changelog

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
