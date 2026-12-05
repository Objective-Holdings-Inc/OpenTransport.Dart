# Changelog

## 0.1.0

- A session dropped without `close` can be collected, so its `NativeFinalizer` releases the native session and its
  streams; the peer-close watcher no longer holds it (issue 37). A stream's `reset` frees it once, and does nothing
  after its session closed. New tests pass `0x1` to every pointer the core reads, show a released finalizer token is
  not freed again, and, under `OT_NATIVE_CONFORMANCE=1`, show the handle count returns to the baseline.
- The core allocates and frees the finalizer token with one allocator (`ot_token_new`, `ot_token_free`,
  `ot_token_count`); Dart no longer allocates it with `calloc`, which on Windows is `CoTaskMemAlloc` and was freed
  with the C runtime's `free` (issue 72). Not exercised on Windows.
- `0x1` passed as text is refused with an error, where issue 37 asked for `None`: a refusal is stricter.
- `nativeBaseAddress` takes the connect address from an explicit `Uri`, else the environment variable
  `OT_BASE_ADDRESS`, else the configuration value `OpenTransport:BaseAddress` the host passes in, and throws
  `BaseAddressException` naming the three when none is set, and the rule of `BaseAddress` judges the value that is set
  (issue 31). There is no default host and no default
  port; nothing is cached. `test/handle_accounting_test.dart` no longer dials a fixed loopback address and port.
