# Changelog

## 0.1.0

- Packaging and Apple hook verification (issue 22): documents the build-from-source publish policy (no prebuilt binaries shipped; `rustup` or a matching Rust toolchain on `PATH` and the target's C compiler/SDK are required), per-platform toolchain requirements (iOS Xcode targets, Android NDK clang path, Windows long-path `CARGO_TARGET_DIR` guidance), and the verified macOS (`aarch64-apple-darwin`, `x86_64-apple-darwin`) and iOS (`aarch64-apple-ios`, `aarch64-apple-ios-sim`, `x86_64-apple-ios`) hook builds (dynamic and static). Adds `tool/verify_hook.dart` to fail non-zero unless `hook/build.dart` emits a non-empty library for each requested target, bumps `native_toolchain_rust` to `^1.2.0` (`CARGO_TARGET_DIR` and `PATH`-cargo support), and adds an isolate-exit/re-initialization test to `test/handle_accounting_test.dart`.
- A stream that the binding refused itself (a FIN in the middle of a frame, a buffer over its cap) is reset and freed in one step, as a reset of the caller is, and a read after that ends at once without a native call (issue 115, the security re-read of issue 98): the call layer that reads a refusal resets nothing, so the handle of every such stream was held until the session closed or the collector ran, and a hostile server could cause it once per call. A refusal is not recorded for a stream that the session already released. New test: a fake core, a refusal frees the handle once, its reset carries the code, a later read ends, and the reset of the call layer is the same reset.
- A stream whose two directions ended frees its native handle (OT-SES-333, OT-SES-951), where it was freed only by a `reset`
  or, much later, by the finalizer after a collection: a session that carries many calls held one handle for each until the
  collector ran. The peer's direction ends with its terminal frame and its FIN, with nothing left buffered, and ours with
  `finish` (a `PROBLEM` also stops our own sending, OT-SES-332). Until the FIN has come a refusal of a frame still resets the
  stream with its code; a FIN with no terminal frame is no end (OT-SES-331), so the call layer's reset frees that stream, and
  a reset that is under way owns the free. The call layer stops reading at the terminal frame, so the stream reads the FIN
  itself in the background once it has delivered a terminal frame: it never holds the call, the read holds the stream weakly
  (a dropped session is still collected), and a peer that never sends the FIN keeps the handle until the session closes or
  the collector runs, as before. A write still running is let finish before the stream is freed, and the control stream is
  never freed this way. The core now finishes, and no longer resets, a send direction the application finished (`ot_finish`
  sets a flag before its task is spawned), so a free that wins the race against that task does not drop what is
  unacknowledged. New tests: a fake core (the order of the FIN and the finish, a PROBLEM, a refusal before the FIN, a FIN
  with no terminal frame, a reset under way, bytes after the terminal frame, a partial frame and the FIN, a write still
  running, a dropped session, the control stream, 300 calls on one session); two Rust tests on a pair of QUIC endpoints (a
  release that wins the race finishes the send half, one that does not resets it); and under `OT_NATIVE_CONFORMANCE=1`, 300
  unary calls against the Notes host leave only the session and its control stream in the handle table, with no collection.
  The slot of a finished call was balanced in the Dart server already; the .NET server released neither its streams nor their
  credit before OpenTransport.NET#205.

- `refusal` of the stream (`DuplexStream`, issue 98 review): the code of a frame the binding refused itself (too large, a stream that ends in the middle of a frame); `peerReset` is the peer's reset only (it also reported those refusals).
- `loseConnection` (the `LostConnection` of `open_transport`, OT-SES-264): closes the native session with code 0 and no reason, which the peer reads as `going-away` and which writes no session close code, and reports `going-away`.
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
