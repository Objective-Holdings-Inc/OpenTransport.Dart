# Changelog

## 0.1.0

- The tests that wait for the garbage collector no longer stop the VM service of the test process (`collect_garbage.dart`): the
  service belongs to the process, in which `dart test` runs every test file, so a file that stopped it took it from another
  file that waited on a collection and that test failed (issue 104).
- `whenPeerReset` of the stream (`DuplexStream`, issue 98): completes with the code when a read or a write of the stream meets the peer's reset or stop; a finish and this side's own reset never complete it.
- Leftovers of the issue 71 reviews (issue 74). `reset` documents and tests that a later call returns the first
  call's outcome whatever its code (only the first code goes on the wire) and that a failed first reset fails every
  later call with the same error and no second native call. `ot_token_count` is documented as a diagnostic. The
  tests' garbage collection leaves a VM service it did not start running, and collects until the asserted state is
  reached (at most five full collections) instead of assuming finalizers ran by the time one returns; the finalizer
  test keeps its owners reachable until it has read the token count. CI gains a Linux step for the offline tests and
  `cargo test`.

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
