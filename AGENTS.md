# OpenTransport.Dart contract

This is the binding contract for everyone working in this repository, human or agent. Closer files
win on detail; nothing here is weakened by a child file.

YOU MUST follow Karpathy guidelines. It is not negotiable.
A finding under "Findings are fixed, not deferred" counts as asked for: the guidelines limit
clean-ups nobody requested, never the fixing of a finding.

## NO HACKS (binding, not negotiable)

Hacks are never allowed. If you cannot fix the actual problem, stop and report the full story to
your human: what you tried, the root cause (file:line, log line, command output), the evidence, why
you cannot fix it, the options you see, and ask for help. Never ship, run or leave behind a
workaround.

Examples of hacks: swallowed or ignored exceptions; disabling or relaxing a check, guard, analyzer
rule, lint, test or certificate validation, and `// ignore` comments of any kind; sleeps and retry
loops that hide a race; hard-coded ids, ports or paths; reflection, `dart:mirrors` or runtime
inspection of types; lenient readers that accept a second wire form; configuration points in
serialization; copies of third-party code without its licence header and an entry in
`THIRD-PARTY-NOTICES.md`; special cases for a vector or a test in product code; killing processes
you did not start.

## Findings are fixed, not deferred (binding)

1. Every finding from a review, test run or investigation (blocker, should, nit or task) is fixed
   inline in the change that surfaced it, before that change counts as done.
2. Filing an issue records a finding; it never defers one. Deferring an item needs the
   maintainer's express, quoted permission for that specific item. "Out of scope", "pre-existing",
   "nit" and "follow-up" are not reasons.
3. A feature, for the version being worked on, is done when no bugs and no outstanding tasks remain
   for it. A slice, milestone, beta or release is not reported done while issues against that
   version are open.
4. Review loop: round 1 is a full review and the author fixes all findings; round 2 re-reads the
   fixes only, and findings that surface in round 2 are fixed too (a security or wire-format fix
   gets a reviewer re-read). A change merges only when no finding is open. A reviewer gives each
   finding a concrete fix and never recommends filing an issue instead.
5. Issues are still opened to track work, with the issue type and labels this repository already
   uses (`docs/agents/issue-tracker.md`, `docs/agents/triage-labels.md`), and the change that fixes
   an issue closes it.

## What this repository is

The Dart and Flutter implementation of OpenTransport: the strict serialization (MessagePack and JSON
with no options), and in later slices the client, the transports and the generator output. The
language-neutral contract (spec, slot table, vectors, conformance, draft matrix) lives in the sibling
repository `OpenTransport`; this repository pins a spec commit (`spec-pin.txt`) and passes its vectors. The .NET
implementation lives in `OpenTransport.NET` and is the byte-for-byte reference for what this
repository must reproduce.

## Rules

1. **Spec first.** Behaviour every language shares starts as a change to `OpenTransport` (spec text,
   vectors, scenario). This repository implements it and proves it with the shared vectors. A vector
   that fails is a bug here or an error in the spec; it is never a reason to relax a reader or to
   special-case a vector.
2. **No serialization configuration (OpenTransport design lock D10, D13, D16).** No options,
   resolvers, converters, naming policies, contexts, switches, annotations or parameters that alter a
   wire form; readers refuse every form but the one. No dependency decodes or encodes the wire for
   us: the numeric codecs are our own (`dart:convert`'s `jsonDecode`, `package:decimal`,
   `msgpack_dart`, `pro_mpack` and `dart_mappable` stay off the wire path).
3. **Exact numbers.** Integers and decimals are never parsed or held through a `double`; a
   conversion to `double` is lossy and its name says so (`toDoubleRounded`). Money is
   `Decimal128`. Floats are rounded and printed with exact big-integer arithmetic.
4. **Targets (design lock D4; spec D15, OT-WIRE-701).** The Dart VM and dart2wasm are the targets; the
   browser target is dart2wasm only. dart2js is UNSUPPORTED for 1.0 (owner decision, 2026-12-06, issue
   OpenTransport.Dart-archive#80): no dart2js build is a supported mode.
   The libraries of the runtime, WebSocket and browser WebTransport packages must still COMPILE with dart2js, because
   Flutter's web build also builds the dart2js fallback of a `--wasm` build: no integer literal above 2^53 that
   JavaScript cannot represent (CI compiles `Scripts/js_compile_check.dart`). The `ensureExactIntegers()` guard is how this package meets
   OT-WIRE-701: where `int` is not exact it throws an `UnsupportedError` when a reader or writer is created
   (and in the 64-bit and wider value factories and conversions), so no value is read or written
   inexactly. Two repo-local Chrome tests check it
   (`packages/open_transport/test/dart2js_refusal_test.dart`,
   `packages/open_transport_generator/test/generated_dart2js_refusal_test.dart`). No reflection and no
   `dart:mirrors`: the generated code of later slices replaces it.
5. **Anti-slop.** No filler layers, no helper whose only job is to forward a call with the same
   signature, no speculative abstraction.
6. **Anti-complexity.** The smallest change that matches the existing pattern. Fixes for findings
   are part of the change ("Findings are fixed, not deferred").
7. **Evidence first.** Prove behaviour with a test that fails without the change; a test run that
   reports no test count is a failure. Wire behaviour is proven by the shared vectors, on the VM and
   on dart2wasm.
8. **Naming and style.** Dart effective style: `UpperCamelCase` types, `lowerCamelCase` members,
   locals and constants, `snake_case` file names. `dart format` formats. Every public member is
   documented. Warnings and infos are errors (`dart analyze --fatal-infos`). The lint set is
   `package:lints/recommended.yaml` with `strict-casts`, not `flutter_lints`: these packages are
   plain Dart libraries, not a Flutter app (a recorded exception to the app lint set).
9. **No product, tenant or personal names** in files, tests or commit messages
   (`dotnet Scripts/BannedTerms.cs`; the pattern comes from `OT_BANNED_TERMS`).
   **No banned NuGet packages**: `FluentAssertions`, `JsonSchema.Net`, `JsonPointer.Net` and
   `Json.More.Net` (owner decision of 2026-12-06, spec issue OpenTransport-archive#87) are never referenced, by any id that
   starts with one either; `dotnet Scripts/BannedTerms.cs --packages` enforces it and needs no pattern.
10. **No secrets** in the repository, ever. Registry keys live in repository secrets that the owner
    adds; agents never create registry accounts or keys.

## Git identity (before the first commit in any new clone)

Run `git config user.email noreply@objective.holdings` in every clone and worktree you use before
your first commit. Keep the configured name. Every commit's author and committer email must be that
address; CI fails otherwise, and no personal email address belongs in any file.

## Commands

The repository is a pub workspace; the runtime package is `packages/open_transport`.

```text
dart pub get
dart format --set-exit-if-changed .
dart analyze --fatal-infos .
cd packages/open_transport
dart test                                             # native VM
dart run tool/embed_vectors.dart                      # copies the spec files for the browser run
dart test -p chrome --compiler dart2wasm test/vector_runner_test.dart test/session
dart doc --validate-links
dart pub publish --dry-run
cd ../..
dart Scripts/ws_base_address_harness.dart             # open_transport_websocket VM offline tests (injects port-0 hosts)
dart Scripts/ws_base_address_harness.dart --browser   # open_transport_websocket browser_connect_test on dart2wasm
cd packages/open_transport_websocket
OPENTRANSPORT_NET=<checkout of OpenTransport.NET> dart test test/loopback_test.dart
dart doc --validate-links
cd ../open_transport_native
dart test test/native_duplex_test.dart test/base_address_test.dart
dart test test/handle_accounting_test.dart            # its own process: it loads the Rust core
OT_NATIVE_CONFORMANCE=1 OT_NOTES_HOST=<OpenTransport.Samples.Notes.dll> dart test test/conformance_test.dart
dart run tool/rust_notices.dart --check               # native/THIRD-PARTY-NOTICES.txt is what Cargo.lock gives
cd ../..
dart test Scripts/test                                # the release version script
dart Scripts/set_version.dart check                   # the published packages are consistent
dart compile js -o build/js_compile_check.js Scripts/js_compile_check.dart   # the libraries compile with dart2js
dart Scripts/check_bundle_no_default_address.dart --require-marker OT_BASE_ADDRESS --require-marker 'WebTransport requires an https URL' --require-marker 'a WebSocket session URL is ws or wss' build/js_compile_check.js
dart compile wasm -o build/wasm_compile_check.wasm Scripts/js_compile_check.dart   # the libraries compile with dart2wasm
dart Scripts/check_bundle_no_default_address.dart --require-marker OT_BASE_ADDRESS --require-marker 'WebTransport requires an https URL' --require-marker 'a WebSocket session URL is ws or wss' build/wasm_compile_check.wasm build/wasm_compile_check.mjs
dotnet Scripts/BannedTerms.cs --self-test
dotnet Scripts/BannedTerms.cs --packages
OT_BANNED_TERMS='<pattern>' dotnet Scripts/BannedTerms.cs
markdownlint '**/*.md'
```

The vector runner reads the spec from the folder in `OPENTRANSPORT_SPEC`, else from the sibling
`OpenTransport` checkout (searched upward from the package, so a worktree finds it), and fails
naming every path it tried; it never skips.

`packages/open_transport_websocket` has two halves. The offline tests run anywhere. The loopback
tests (`test/loopback_test.dart`, tag `live`) build `test/host` against the OpenTransport.NET checkout
named by `OPENTRANSPORT_NET` and run it on port 0. They are the only proof of the live handshake, the
404 and 503 refusals, the pongs and the keep-alive. Without the variable they report skipped, and a run
that skipped them is not a pass for this package. CI runs the offline tests only: it has no credential
to read the private OpenTransport.NET repository.

`packages/open_transport_native` builds its Rust core through `hook/build.dart`. Its live tests
(`test/conformance_test.dart`) need the Notes sample of OpenTransport.NET, built and named by
`OT_NOTES_HOST`, and `OT_NATIVE_CONFORMANCE=1`. They are the only proof that a session dropped without
`close` is released by its finalizer against a real session. Without the variables they report skipped,
and a run that skipped them is not a pass for this package. CI (on Linux, when Actions are on) runs the
offline tests of `open_transport_native`, which build its Rust core, and `cargo test` in
`packages/open_transport_native/native`; the live test stays a local run.

Heavy jobs (a `dart2wasm` or `dart compile` build, a browser test) run one at a time per agent and
go through the machine's slot runner where there is one. Build outputs never go to `/tmp`.

## Review

Internal and agent-driven: a quality review (`ot-review-quality`) and a security review
(`ot-review-security`, on a different and stronger model) per PR; ledgers are posted as COMMENT
reviews. No GitHub review bot, no Copilot review. Rounds and findings follow "Findings are fixed,
not deferred", and so do the reports of the vendored skills (`code-review`, `diagnosing-bugs`): a
label such as "scope creep", "judgement call" or "note it" never excuses leaving a finding unfixed.
A change merges after green local gates and an APPROVE ledger.

## Process hygiene

Keep a ledger of every process you start (PID, what, why, Chrome included); tear everything down
when the task ends and list what you started, stopped and left running in your report.

**No registry credential on an agent host.** An agent host never holds a login or an API key for a package
registry (NuGet, pub.dev or any other) or a token that can create a release. Packages are published only by the
release workflow, in a protected environment that a human approves, or by the owner by hand. Reviewers and helper
agents are read-only: they never run a command that writes to a remote (publish, login, token, push, release,
workflow dispatch, a write through the GitHub API). Run any command that can publish only with its dry-run flag. A
brief that says so enforces nothing; the absence of the credential does (a read-only reviewer once published a
package with a stored login).

## Releases

`main` is development and never publishes. A push to `beta` cuts `X.Y.Z-beta.N`;
`production` is only ever fast-forwarded to a commit that already carries a beta tag. A cut tags the
verified commit `vX.Y.Z[-beta.N]` and starts `publish.yml` on the tag, which publishes the four
published packages in lockstep to pub.dev through OIDC (no secret) after the owner approves the
environment `pub-publish`. `docs/release.md` has the procedure, the first manual publish and the
rollback. GitHub Actions are disabled on this repository by the owner until he switches them on;
every gate runs locally.

## Agent skills (process config — not coding MUSTS)

Matt Pocock–style process skills live under `docs/agents/` (`README.md` index). Specs and tickets
are GitHub issues (`issue-tracker.md`). After grilling, `/to-spec` publishes the issue and
`/to-tickets` creates tickets; title work `#N`. PR review: skills `ot-review-quality` and
`ot-review-security` (internal; never watch GitHub Actions; never assign `@copilot`, never
comment `@copilot`). Not a substitute for the coding MUSTS above.
