# Changelog

## 0.2.0

- C32 unified `security.roles` (spec pin 20b65f23, issue 133, OT-SES-312, 316, 253, 612). `OperationDescriptor.roles` is `List<String>?`: `null` is anonymous (never a client channel or a push), `[]` is deny-all (`holdsAny([])` is false), and a non-empty list is any-of. Missing authentication is 401 `unauthenticated` before the role gate; a principal that holds none of the listed roles is 403 `forbidden`. `OT-SES-312` does not run on `roles: null`; those long-lived streams survive a refresh that demotes the principal (`refresh-demotes-keeps-null-roles-stream`). `OperationCall.principal` is nullable. `SessionOptions.allowAnonymous` still gates only a null `AUTHENTICATE` token.
- The server options of spec a059841 (issues 117, 103; OT-SES-005, OT-SES-224, OT-SES-944, OT-SES-223, OT-SES-227): `SessionOptions.maxSessions` is **required** (no default, no ceiling; a value below one throws from `validate`), and `SessionSlots(options)` is the cap of the host, built from that option (there is no second number): `SessionConnect.accept` takes a slot of it for an accepted `CONNECT` or upgrade (the check against the cap and the taking are one step) and gives it in `SessionConnectResponse.slot`; it answers 503 with no body when the host drains (`SessionSlots.drain`) or holds `maxSessions` sessions. A refused request holds no slot, and the caller returns the slot with `SessionSlot.release` when the transport has ended: a slot is returned once, and a second return throws. `SessionConnect.accept` takes `slots` in place of `takingSessions`. `SessionOptions.maximumCredentialLifetime` is at least 30 seconds and at most 24 hours (it was only greater than zero), and `SessionOptions.terminalWriteDeadline` (new, default 5 seconds, greater than zero and at most 30 seconds) is the deadline of OT-SES-944 that was a constant. It bounds the `END` and the `PROBLEM` that a handler writes too (they were unbounded): when the transport has not taken the frame by the deadline, the write is abandoned and the stream is reset `internal-error`. The `expiresIn` that a server sends is at most the maximum credential lifetime, whatever the wall clock does between the computation of the expiry and the send (a clock that steps back no longer makes a lifetime above 24 hours). The server is ready from the moment it hands `AUTHENTICATED` to the transport and no longer after the transport reports the write complete: a stream that arrives while the write is pending is served, not reset `refused` (OT-SES-223). A validation that returns inside the handshake budget is judged as OT-SES-221 requires (tested at 9,900 ms of 10 s).
- The client of OT-SES-265, OT-SES-111 and OT-SES-242 of spec a059841 (issues 117, 120 and 123): an automatic `REFRESH` is sent no sooner than ten seconds after the client read `AUTHENTICATED` (the first one) or after it sent the previous `REFRESH` that was answered with `REFRESHED`, whatever lifetime the peer sends (a server that answers every `REFRESH` with a lifetime of one microsecond no longer drives the token provider at the rate of a round trip, issue 120); a refusal or a failure of the provider is the backoff of OT-SES-258 and not the floor. A REFRESH of the application counts as the previous one, and an automatic refresh that was due behind it is not owed after its answer (the answer sets the next moment). `expiresIn` of `AUTHENTICATED` and `REFRESHED` is greater than zero and at most 24 hours (86,400,000,000 microseconds): another value is refused and the client closes `protocol-violation` (`SessionLimits.expiresInCeilingMicroseconds`, `SessionLimits.refreshFloorSeconds`).
- A server charges every `MESSAGE` a client sends and the payload of every `OPEN` to the per-session byte budget `sessionBufferBytes`, at its payload plus 64 bytes for each value in it, counted from the bytes by the walk of OT-SES-354 (MessagePack: one count for every token, a map key included; JSON: every value and every member name; no recursion and no state per level), before the value is decoded and judged (OT-SES-353, OT-SES-341, OT-SES-106; issue 129, which folds issue 126). A charge that does not fit the budget closes the session `overloaded`, with no `PROBLEM`, whether or not the value would be refused (a value deeper than 64 levels included); a message that fits is handed to the handler at once and its charge is returned, so a refused value is released before the `PROBLEM` is queued. A handler of this library reads the frames of its call itself and decodes them: the `OPEN` is charged when the session reads it, and a `MESSAGE` when the handler's `read` takes it; the read of a message that does not fit returns null, the session closes, and no `PROBLEM` is written. The spec pin moves to 76b8cef (the walk, `conformance/session/message-values.json` of 33 payloads, and 8 scenarios of `operations.json` and `limits.json`).
- `SessionClient.endCause` and `ProblemCodes.protocolCodeOf` (issue 103): the failure that ended the session when the client ended it as a lost connection, which a generated client puts in the `SessionCancelled` of a call that was in flight; and the code of a protocol problem (section 6.2 of the session spec), the one part of a problem that a message may repeat (OT-SES-404). The generated problem classes use it and no longer hold a copy of the table.
- `DuplexStream.refusal` (issue 98 review): the code with which a binding reset the stream after it refused a frame itself (too large, held
  past a limit, a stream that ends in the middle of a frame, a frame after the peer's `END`); never the peer's reset, and `peerReset` is
  the peer's reset only. `SessionFrames.read` reports a stream that its binding refused as `refused`, so every generated client throws
  `frame-error` for it, as it does for a frame the codec refuses; a binding's own refusal was a clean finish (`missing-end`) on the
  WebSocket and a peer reset on native and in the browser. A third-party implementation of `DuplexStream` has to add the getter (null
  when it never refuses a frame itself).
- The client of OT-SES-263, OT-SES-264 and OT-SES-412 of spec 96a1802 (issue 103), and the `PROBLEM` and `RESET` rules that go with them. The spec pin itself moves in the alignment pull request that brings the catalog reader up to that spec.
  - **A token provider that fails (OT-SES-263).** The provider of an automatic refresh that throws, gives no token (an empty text), or gives the token of the last `REFRESH` again, has failed that attempt: no frame is written, the failure is counted with the refusals of the server (the delays are 5, 10, 20 and 40 s and then 60 s, a refresh that works resets them), and the attempt is reported once. Where the schedule of OT-SES-258 stopped silently at a repeated token and raised an unhandled error for a provider that threw, it tries again. A refresh that the application asks for fails with the error of the provider, as before, and has no schedule.
  - **`SessionClient.onAuthenticationRefreshFailed` takes a `Problem?` (changed signature, owner decision 2026-12-14: "Reserve the types + nullable event").** A `Problem` for a refusal of the server (the session goes on) or for the two problems the client builds itself (OT-SES-412: 503 `token-provider-failed` for the failed provider, 503 `connection-lost` for a lost connection; `detail` null, no `errors`, nothing of the exception in them); null when the session closed and there is no problem to give: the server answered the `REFRESH` of an automatic refresh with a `PROBLEM` that the client refuses, and the schedule ends with the session. A listener `(Problem problem)` becomes `(Problem? problem)`.
  - **Reserved types (OT-SES-412).** `ProtocolCodec.readProblem` refuses a `PROBLEM` whose `type` is `https://opentransport.dev/problems/token-provider-failed` or `.../connection-lost` (byte for byte, whatever the status, title and members) with `WireReason.range`, as a status outside OT-SES-401 is refused: on the control stream the session closes `protocol-violation` and a `refreshAuthentication()` that awaits it fails with `SessionCancelled`; on an operation stream the generated client resets `frame-error` and fails with `range`. `OperationCall.writeProblem` answers a handler's problem with a reserved `type` as 500 `internal-error` (OT-SES-410).
  - **`LostConnection` (new public interface, owner decision 2026-12-14: "Yes, add LostConnection (Recommended)", OT-SES-264).** `abstract interface class LostConnection { void loseConnection(); }` closes the transport's side with no session close code and records `going-away`. The in-memory session, and the WebSocket, native and browser sessions, implement it; a `DuplexSession` of a third party that does not is unaffected: the client then stops it with `cancelPending` and reports `going-away` itself (`SessionClient.closeCode`). A client whose control stream is lost to a failure of its own transport (a read that throws; a reset or a FIN of the server is OT-SES-201), or whose write of a frame of the control stream fails (the handshake and a `REFRESH` included), ends the session as a lost connection: a `refreshAuthentication()` that waits, and the handshake, fail with `SessionCancelled` (not with the error of the transport); an automatic refresh reports the failed attempt once with `connection-lost`; `openCall` and `openClientChannel` fail at once with `SessionCancelled` and open no stream. A call that was in flight when the connection is lost sees its stream end (the in-memory session ends the reads of its streams, as the other bindings do), and the generated client fails it with `SessionCancelled`, with `SessionClient.closeCode` saying why (OT-SES-241, OT-SES-264; the generator change is in the alignment pull request that moves the spec pin; until a client is generated again, such a call fails with `missing-end`).
  - **A close of the client that its transport fails (security re-read of issue 98, finding N1).** `SessionCancelled` takes an optional, read-only `cause` (new public member; owner decision 2026-12-14: "Yes, add `cause` (Recommended)"): when the transport cannot close the session (the browser binding fails when it cannot tear a stream down), a handshake or the control loop that awaits that close stops the client, as `dispose` does, and fails with `SessionCancelled(cause: <the failure>)` instead of an error of the transport; `toString` names the type of the cause and nothing of its text. A close that nothing awaits (a datagram or a stream of the server) leaves the failure to the zone, loud and not swallowed (issue 118).
  - **Findings of the reviews of this change, fixed here.** `OperationCall.writeProblem`, `endWithProblem` and a `PROBLEM` frame written to `OperationCall.stream` all answer a reserved `type` as 500 `internal-error` (a handler could put one on the wire through `stream`). A token provider that fails after the session ended is no unhandled error (it ends the attempt with `SessionCancelled`, and a lost connection still reports `connection-lost` once). A control write that fails because the server reset or stopped the control stream is a `protocol-violation` (OT-SES-201), not a lost connection. The error of a failed control read or write, or of a close that the transport fails, is the `cause` of the `SessionCancelled` that the waiting refresh, the handshake and a later call get; a `loseConnection` that throws does not stop the client from stopping, and its failure goes to the zone, loud. The null report of `onAuthenticationRefreshFailed` is made once for every refused answer to an automatic refresh and after the close has started (a listener sees the closed session). The control loop awaits every close of the client, so a failing close reaches a waiting refresh as its `cause`. A write to `OperationCall.stream` is one frame: a `PROBLEM` that is not exactly one whole frame, or any frame followed by more bytes, is refused with an `ArgumentError`, so that no write carries a reserved `type` past the check. A listener of the client that throws no longer stops the client: its error goes to the zone. `openCall` fails at once after any end of the session (a close, a dispose), and `SessionClient.closeCode` keeps the `going-away` of a lost connection. `AuthenticationRefreshFailed.toString` holds the status and the code of a protocol problem, and no text of the peer (OT-SES-404).
  - The five client scenarios of the spec for these rules (`client-token-provider-throws-on-automatic-refresh`, `client-refresh-answered-with-a-local-problem-closes`, `client-automatic-refresh-answered-with-a-local-problem-closes`, `client-loses-its-control-stream-and-ends-the-session`, `client-refresh-write-fails-ends-the-session`) are walked in `client_local_problems_test.dart`; the registry of `conformance_test.dart` names them when the pin moves.
- The per-session byte budget of OT-SES-930 for what the server holds to send (issue 101): `SessionOptions.sessionBufferBytes` (default
  16 MiB, at least one byte and at most 16 MiB, an `ArgumentError` otherwise; a server may lower it and never raise it) and
  `SessionLimits.frameHoldOverhead` (64). `SessionServer.push` charges each queued call its payload plus 64 bytes until the
  transport has taken it or the channel drops it, the queues of every hub of the session share the budget, and a call that
  would pass it is `ClientPushResult.closed` and closes the session `overloaded`. The server holds nothing else to send or
  deliver that a Dart server transport does not count (none exists yet).
- The client channel host (issue 97, OT-SES-611, OT-SES-613): `OperationDescriptor.hubKey` names the hub of a `push` operation and of
  a client channel (as NET's `HubKey` does). `SessionServer.push(operationKey, write)` queues one
  server-to-client call on the open client channel of its hub and returns `ClientPushResult` (`queued`, `refused`:
  never writable, `closed`: no channel that takes calls); `whenClientChannelReady(hubKey)` completes when the channel's
  `END` was read (false when the session closes, drains or stops, or the hub ends first); `endClientChannel(hubKey)`
  ends the channel with `END` after the queued calls. A channel takes calls from its `END`; at 1,024 queued calls
  (`SessionLimits.clientChannelQueueCalls`) or 4 MiB of payload (`clientChannelQueueBytes`) it ends with `PROBLEM` 503
  `client-too-slow` (`ProblemCodes.clientTooSlow`) after the calls already queued; what is left of a channel that must
  end (a full queue, a hub that ended) is bounded by the deadline of OT-SES-944 (`SessionLimits.terminalWriteDeadlineSeconds`,
  5 s from the moment the queue reached its limit or the hub ended), else the stream is reset `internal-error` and its slot
  released; the client opens it again.
  A server without a handler keeps the channel open for the hub; with a handler the queue runs while the call does, and a
  channel that the hub or the queue ended cancels the call. The
  per-session byte cap that the queues count toward (OT-SES-930) is issue 101. The scenario `client-channel-too-slow` is
  walked in `client_channel_host_test.dart`.
- `DuplexStream.whenPeerReset` (issue 98): completes with the code when the peer resets the stream, at any time, after
  the peer's FIN too; never for a finish. `peerReset` stays the getter. The in-memory, WebSocket, native and browser
  streams implement it (a WebTransport stream when a read or a write meets the reset), and a decorator forwards it.
  `SessionServer` cancels the call of every operation stream the client resets (OT-SES-501).
- `SessionServer` judges the client channel of a hub as OT-SES-313 and OT-SES-320 say (issue 80): an `OPEN` of a
  channel while one of that hub is open on the session is answered 409 `client-already-open` (the key
  `<hub path>/client` names the hub). The session layer reads the client direction of a channel itself: the handler runs
  once the `END` is read, and the call is judged again (ending, role) at that point; another frame, or a FIN without
  `END`, resets the stream `frame-error` (`too-large` for a frame over the limit), and a frame after `END` does as well.
  A reset by the client cancels the call of any shape (`OperationCall.cancellation`), also one that follows the client's
  FIN, so the handler of a channel returns and the channel can be opened again; `SessionClient.openClientChannel` sends `END` and FIN, so a
  cancelled channel does not stay open (issue 98). A handler of a channel must not read its stream. A `PROBLEM`
  that the session layer sends while it judges an `OPEN` is followed by a reset with `cancel` (`STOP_SENDING` on
  WebTransport, `RESET` on the WebSocket; OT-SES-332, OT-SES-500); one that a handler writes (`OperationCall.writeProblem`, the demote of a refresh) is too, unless the client's `END` was read. The
  scenarios of `hubs.json` whose subject is the server and that the library can run are walked in
  `hubs_client_channel_server_test.dart`; `client-channel-too-slow` (the queue of OT-SES-613) stays a named gap (issue 97).
- A wait the host timer cannot take no longer fires at once or early (issue 89). A browser `setTimeout` reads its wait
  as a signed 32-bit number, so on dart2wasm a wait above 2^31-1 ms (about 24.8 days) fires at once or after a shorter
  time, and a credential lifetime that long made the expiry timer of `SessionServer` arm itself again every few
  milliseconds and the refresh timer of the client fire early. `SystemSessionClock.schedule` now waits in timers of at
  most that length and calls back once, at the end.
- `SessionServer` serves operation streams only once the write of `AUTHENTICATED` has completed, so a stream that arrives
  while a peer holds that write back is reset `refused` (OT-SES-223, issue 90); `isReady` is true from then on. A control
  write that waits when the session closes or the server is disposed ends as a cancelled write, not as a transport error.
- `SessionServer` hardening of the close path (issue 91): it admits no operation stream, and serves no `OPEN`, once a close
  or a stop has begun or the clock is at or past the expiry plus grace (a late expiry timer then closes the session
  `auth-expired` from the admission); the expiry timer is cancelled when the run ends; and `dispose` closes a session that
  is still open `going-away` (OT-SES-231), so a handler is not left running on an open session after the server stopped
  watching its expiry. `dispose` ends the run first and completes when the transport's close completes; a close that
  throws still ends the run and its error reaches the caller.
- A control stream that cannot be written stops the client (OpenTransport.Dart issue 75): when the write of a `REFRESH`
  throws, `SessionClient` stops as `dispose` does (loops, refresh timer, waits; the transport stays the host's to close)
  and `refreshAuthentication` throws `SessionCancelled`, whether the bytes left or not and whatever answer was already
  read; it used to keep the session open, rethrow the transport's error, and, for an automatic refresh, leave that error
  unhandled. A frame read in the turn the client stops is no longer acted on, a refresh that follows throws
  `SessionCancelled`, and no refresh timer is armed after the client has stopped.
- A session ends at its credential's expiry plus grace (OT-SES-225, issue 86). The expiry timer of `SessionServer` read
  the clock when it fired and, finding it before the deadline, neither closed the session nor armed the timer again, so a
  callback that ran early (a system timer takes whole milliseconds and counts on another clock than the wall clock) left
  the session open past its credential. It now arms the timer for the time that is left, rounded up to a whole
  millisecond, so a timer that is early again waits again and never spins.
- The libraries compile with dart2js, which `flutter build web --wasm` also runs as its fallback:
  `RefreshSchedule.maxMicroseconds` is `(1 << 59) - 1`, the same value on the VM and dart2wasm as the 61-bit literal it
  replaces (dart2js refuses such a literal: "can't be represented exactly in JavaScript"). A JavaScript run is still
  refused at run time by `ensureExactIntegers()`. CI compiles `Scripts/js_compile_check.dart`.
- First publication on pub.dev (`0.2.0-beta.N`, then `0.2.0`). The archive holds `lib`, the README, the CHANGELOG and the
  LICENSE; the tests, tools and benchmarks stay in the repository, because they read the spec checkout beside it.
  `package:decimal` is constrained to the patch releases of 3.2 (`>=3.2.7 <3.3.0`; it was `3.2.7`) because the
  registry refuses a constraint that allows one version; a new minor of it is judged by hand (issue 38).

## 0.1.0

- Spec commit a60e383 (issue 57): the duplex-hub fixture of the specification models `authorizeUrl` as a `uri` member;
  no runtime change, the `uri` kind of issue 55 already covers it. The vectors are unchanged between 5728bc4 and
  a60e383.

- A `uri` kind (issue 55, spec commit 5728bc4, OT-WIRE-420 to 422, point P82, design lock C18): `UriValue`, the wire
  text beside a `dart:core` `Uri`, with `readUri` and `writeUri` on both readers and writers. The wire form is the form
  of a `string`; the reader judges the narrowed RFC 3986 grammar of `number-text.md` section 9 (an absolute URI with
  an authority, a scheme of 2 to 64 characters, seven scheme names excluded, no user name, ASCII, at most 8,192 bytes)
  before it builds the `Uri`, in the order of OT-WIRE-421 (`too-long` on the declared length for MessagePack and at the
  closing quote for JSON). `Uri.parse` normalizes and equality is the text's, so the value keeps the text and the writer
  writes it. `UriValue.parse` refuses a text with the reason a writer refuses it for. The 350 `uri` cases of `wire.json`
  and the cases that hold a `uri` in a list, a map and a nullable run on the VM and dart2wasm (`wire.json`: 671 cases);
  `uri_value_test.dart` holds the order of the faults, the bound, the equality and a corpus of 176,890 texts of the
  grammar that `Uri.parse` must build (the tripwire of `tools/UriHoldCheck` on this SDK; the `Uri` is built with no
  guard, because a grammar text that Dart cannot build is a defect of the specification to report, OT-WIRE-422, and
  the fuzz and mutation tests of `wire_fuzz_test.dart` cover `uri`). The five `uri-*` scenarios of `operations.json`
  are classified in `conformance_test.dart`: `uri-round-trip` is walked by the generator package, the four of a server
  subject are out of scope. The check is of syntax only:
  `javascript://host/...` and `127.1` hosts are accepted, a user name is refused, and a consumer allow-lists the scheme
  and host of its own parse (see the README).

- Session-only hub operations (issue 54, spec commit b0c1f42, OT-CAT-061): the session server already serves a
  `unary`, `server-stream` or `client-stream` operation of a hub that lists the session pair only, as it serves any
  operation of its catalog; no runtime change. `hub_session_only_test.dart` walks `hub-session-only-unary`,
  `-server-stream`, `-client-stream` and `-needs-a-principal` of `hubs.json` on both transports and both codecs. The
  REST 405 of `rest.json::rest-session-only-hub-operation` belongs to a REST host, which this library is not. The
  scenarios of spec `e785e9e` that came with the move (the five OT-SES-262 `refresh.json` scenarios,
  `session.json::anonymous-expiry-from-authenticated`) are classified later slice (issues 53, 52).

- Anonymous operations (issue 85, spec commit abfab39, OT-CAT-120, OT-SES-226 and 316): `SessionClient` already opens
  an anonymous session with no token provider; its documentation now says that such a session calls the operations the
  catalog marks anonymous and that the server answers every other `OPEN` with 401, which the client does not judge. The
  scenarios that judge a server (`anonymous-operation`, `anonymous-operation-on-authenticated-session`,
  `rest-anonymous-operation*`, `anonymous-message-over-operation-limit`) are classified out of scope in
  `conformance_test.dart`, with issues 89 (the session server) and 90 (a REST client); this library has neither.

- dart2js is unsupported for 1.0 (owner decision, 2026-12-06, issue 80): the browser target is dart2wasm only. No code
  change: the `ensureExactIntegers` guard is how this package meets OT-WIRE-701 (it refuses when a reader or writer is
  created where `int` is not exact), and no dart2js build is a supported mode (design lock D4, change record C8; spec
  commit abfab39, D15 and C15).

- `package:open_transport/decimal.dart` (issues 33 and 77, owner answer "The lock wins: Decimal128"): `toDecimal()` on
  `Decimal128` and `toDecimal128()` on the `Decimal` of `package:decimal` (3.2.7, Apache-2.0, pinned exactly). The
  conversion is exact both ways for the value; `toDecimal128` gives the datum of the plain text (the smallest
  exponent that holds an integer of more than 34 digits) and refuses a value no decimal128 holds with `range`
  (OT-WIRE-307), and `toDecimal` refuses NaN and the infinities with `non-finite`. A nonzero multiple of 10^6145
  (`1e1000000`) is refused at once, and trailing zeros move into the exponent in one step. A value with many
  fraction digits is not refused cheaply: `package:decimal` builds 10^scale to read its scale (`1e-1000000` takes
  about a second, `1e-10000000` over a minute), so `toDecimal128` is the slow path for untrusted values. The safe
  path for untrusted text is the new `parseDecimalText(String)`: it reads the text itself in time linear in its
  length, builds no `Decimal`, refuses `range` before any large integer is built (`1e-1000000000` in
  milliseconds) and `syntax` for text that is not a decimal literal, and gives the same datum as `toDecimal128`. A test scans `lib` so that only `lib/decimal.dart`
  names `package:decimal` and nothing names `jsonDecode`, `msgpack_dart` or `pro_mpack` (AGENTS.md rule 2). The slot type of a generated DTO
  stays `Decimal128`: `Decimal`'s public text, `scale` and `==` are those of the value, so it cannot carry the datum a
  reader must return (OT-WIRE-303: `1.50` and `1.5` are distinct data). No reader or writer imports `package:decimal`.

- `Int128` and `Uint128`: `fromBigInt`, `fromInt`, `parse` and `toBigInt` (and with it `toString`) call
  `ensureExactIntegers` again (issue 29); only the const `fromParts` cannot. Where `int` is not exact, a
  value built through `fromParts` (a const default of a generated constructor) is therefore held without a refusal, and
  is refused when it is converted (`toBigInt`, `toString`) or when a reader or writer is created to read or write it;
  no value is read or written inexactly (OT-WIRE-701).

- Anonymous sessions (OT-SES-226, issue 40, as OpenTransport.NET PR 170). `SessionOptions.allowAnonymous` (default
  false) is the server's opt-in: a null `AUTHENTICATE` token then opens a session with no principal that lasts the
  credential cap; every `OPEN` in it is 401 `unauthenticated` (catalog format 1.0 has no anonymous marker, open point
  P58), a `REFRESH` closes it `protocol-violation`, and it closes `auth-expired` at the cap plus the grace. The
  validator is never called for a null token, with or without the opt-in (breaking:
  `CredentialValidator.validate` takes a non-null `String`). `SessionClient(tokens: null)` sends a null token,
  schedules no refresh, and `refreshAuthentication()` throws `StateError` without writing a frame. The conformance
  gate now counts `anonymous-session` in slice.

- `RefreshPolicy.accept` returns `FutureOr<bool>` (interface change, issue 62). The server waits for the answer
  inside the one refresh deadline it shares with the credential validation (`refreshValidationDeadline`,
  OT-SES-261); past it, or when the policy throws or fails, the session closes `internal-error` and a late answer
  is discarded. New `SessionOptions.onHostFault(error, stackTrace)`: what the validator, the refresh policy or an
  operation handler threw, for the host's log only; nothing of it reaches the wire.
- A handler that throws ends its call with `PROBLEM` 500 `internal-error` and no detail, unless its direction has
  already ended or the peer reset the stream (OT-SES-410, issue 14). It used to leave the direction unended and the
  error uncaught.
- An operation stream that has not sent `OPEN` 10 s after it opened is reset `timeout` and gives its slot of the
  concurrent cap back (section 12, `SessionLimits.openDeadlineSeconds`, issue 16).
- The control read made while `holdAuthentication` holds the handshake is the control loop's next read: at most one
  control read is pending, so no frame can go to a read nobody awaits (issue 15).

- `SessionClient.openClientChannel` finishes the client direction (WebTransport FIN) right after its `END`
  (OT-SES-330, issue 75). `MemoryDuplexPair`: `finish` ends this direction only; the finishing side still reads
  the peer until the peer finishes or a side resets (issue 18). It used to end both directions.

- `SessionLimits.sessionBufferedBytes` (16 MiB, OT-SES-930 and OT-SES-950) and
  `SessionLimits.webSocketSilenceSeconds` (30 s, OT-SES-940), for the WebSocket binding
  (`package:open_transport_websocket`, issue 38).

- The base address is injected and never defaulted (issue 31, the contract of OpenTransport.NET issue 74).
  `BaseAddress.resolve` in `package:open_transport/session.dart` takes an explicit `Uri`, else the environment value
  `OT_BASE_ADDRESS`, else the configuration value `OpenTransport:BaseAddress`. An empty or whitespace-only string is
  not set. The first source that is set is judged by one rule, the one of OpenTransport.NET: scheme `https` or `wss`,
  `ws` only for a loopback host (an injected address cannot make a session cleartext to a remote host), a host, no
  userinfo, no query, no fragment, no port 0, and no control character in a string (a trailing newline included). A
  refusal names the source, does not fall through to the next, and never shows the value or its host. With none set
  it names all three. The connectors still take `https` only and refuse the rest themselves; the rule is for a
  later WebSocket path. Nothing is cached. A source scan test fails on a default host name, a loopback or wildcard address or a fixed
  port in any package, fixture, golden or doc.

- A fault in a credential validation closes the session `internal-error` with the code name only and no `PROBLEM`
  (OT-SES-227, OT-SES-261). `SessionServer` bounds the validation of `AUTHENTICATE` by the handshake budget counted from
  the session being established (the one handshake timer; an `AUTHENTICATE` that has not arrived is still
  `handshake-timeout`), bounds the validation of a `REFRESH` by the new `SessionOptions.refreshValidationDeadline`
  (default 10 s, above zero and at most 30 s; it was the handshake timeout), discards a late result, and closes the same
  way when the validator or the refresh policy throws, including a validator that fails with `SessionCancelled`. It no
  longer writes a `PROBLEM` 500 first. A validator or a policy that blocks its caller synchronously cannot be
  interrupted on one isolate (the spec question is OpenTransport issue 67, the async policy is Dart issue 62), so
  Dart does not meet that sentence of OT-SES-227 and the blocking-hook sentence of OT-SES-261: the session is held until
  the call returns, then its answer is discarded because the deadline passed, and the session closes `internal-error`.
  The conformance gate classifies `handshake-validation-deadline-expires`, `handshake-validation-deadline-is-the-handshake-budget`,
  `handshake-validation-throw-closes`, `refresh-validation-deadline-expires` and `refresh-validation-refusal-keeps-session`
  in slice with driven tests on both transports, and names every unclassified id at once.
- `SessionClient.refreshAuthentication()` throws `SessionCancelled` when the session has ended or ends before
  `REFRESHED`; it used to wait forever when the server closed the session.
- Session options carry the WebTransport idle timeout and keep-alive interval of OT-SES-021
  (`idleTimeout` default 30 s, floor 30 s, ceiling 1 h; `keepAliveInterval` default and maximum
  10 s, minimum 1 s). Values outside those bounds are refused before serving or connecting, with no
  silent cap. This slice has no transport binding; the values are for the native binding to apply.
- `Int128.fromParts` and `Uint128.fromParts` are const constructors so a generated DTO constructor default can name
  them (OT-CAT-110). Readers and writers still refuse to start under dart2js.
- Session layer of `spec/session.md` as `package:open_transport/session.dart` (serialization stays in
  `open_transport.dart`, design lock D10): frame codec (1-byte type, shortest QUIC varint length, bounded payload),
  `HELLO` / `AUTHENTICATE` / `AUTHENTICATED` / `REFRESH` / `REFRESHED` / `DRAIN` / `OPEN` / `PROBLEM`, connect checks
  (OT-SES-001, 005, 010, 012, 013), client refresh schedule of OT-SES-258 on an injectable clock, and a
  `CredentialValidator` the library never parses. Record hubs, anonymous sessions and the native binding are later
  slices. Vectors: `session.json` (81 cases).
- A uuid is the `UuidValue` of `package:uuid` (OpenTransport design lock D20): `readUuid` returns it and `writeUuid`
  takes it, and `WireUuid` and the `open_transport_uuid_value` package are gone. The reader accepts the ext `0x11` and the
  canonical lowercase text only; the writer writes the canonical lowercase text from the 128 bits however the value was
  built (a value whose text is no uuid is `non-canonical-text`, and `writeUuid` returns the `WireReason` now). A map may
  have uuid keys (OT-WIRE-513): `MessagePackReader.readMapUuidKey`, `JsonReader.readMapUuidKey`,
  `MessagePackWriter.writeMapUuidKey` and `JsonWriter.writeMapUuidKey` judge the key as a uuid, then its order by the 16
  bytes (sort a `Map<UuidValue, V>` with `MapKeyOrder.compareUuid`, never by the text a `UuidValue` was built with). The
  uuid writers are `@useResult`. The package depends on `package:uuid` and `package:meta`.
- Objects, unions and `json` values on MessagePack (OpenTransport design lock D19): `MessagePackReader.beginObject`,
  `readUnionStart` and `readJsonValue`, `MessagePackWriter.writeUnionStart` and `writeJsonValue`. An object is an array of one
  item per member in position order, a union is `[case rank, members...]`, a `json` tree is a MessagePack value tree. Both
  `readJsonValue` readers now refuse a whole binary64 of 2^63 or more (`range`), as the writers do (OT-WIRE-001, OT-WIRE-542).
- `JsonWriter.writeJsonValue` refuses a whole number of magnitude 2^63 or more with `range` (OT-WIRE-542), and
  `JsonReader.readUnionStart` gives `wrong-type` or `null-not-allowed` for a `$type` that is not a string (OT-WIRE-531).
- Objects, unions and `json` values on JSON: `JsonReader.beginObject`, `readMemberName`, `endObject`, `readUnionStart`,
  `readJsonValue` and `refuse`, `JsonWriter.writeMemberName`, `writeUnionStart` and `writeJsonValue`, and the immutable
  `JsonValue` tree.
- Strings (strict UTF-8), bytes, uuids, dates, times, datetimes, lists, maps and nullables on both wires, with
  `JsonReader`, `JsonWriter` (replacing `JsonNumberWriter`), `LocalDate`, `LocalTime`, `OffsetDateTime`, `WireUuid`,
  `MapKeyOrder` and `WireEnums`.
- Decimals compare and hash by value; `sameDatum` is the identity of the bits.
- The strict numeric core: IEEE 754 integers, binary floats and decimals, exact `Decimal128`
  arithmetic, and the strict MessagePack and JSON number readers and writers.
