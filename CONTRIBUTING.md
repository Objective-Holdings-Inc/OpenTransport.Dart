# Contributing to OpenTransport.Dart

1. Read `AGENTS.md` (the binding contract), `CONTEXT.md` (vocabulary) and `DESIGN-LOCK.md`
   (decisions that change only with the owner's say-so). Before your first commit in a clone or worktree, run
   `git config user.email noreply@objective.holdings` (keep your configured name).
2. Build and test: `dart pub get`, `dart format --set-exit-if-changed .`, `dart analyze --fatal-infos .`,
   then `dart test` in `packages/open_transport` (and the dart2wasm run of the vector runner and the session slice, see `README.md`).
3. Every public member is documented; `dart doc` is part of the gate.
4. Behaviour that two languages must share starts as a change to the `OpenTransport` spec repo.
5. Reviews are done by maintainers and their review agents; there is no automated review bot.
   A change merges after the local gates are green and the review ledger approves it; findings are
   fixed in the change (`AGENTS.md`, "Findings are fixed, not deferred").
6. Licence: MIT. By contributing you agree your contribution is MIT-licensed.

Banned packages: `dotnet Scripts/BannedTerms.cs --packages` fails (exit 1, with file:line) on a NuGet package id that
equals or starts with a banned one, in any tracked `*.csproj`, `*.props`, `*.targets`, `*.fsproj`, `*.vbproj`,
`packages.lock.json` or `#:package` directive, whatever the layout. Banned: `FluentAssertions` (no commercial or
community-licensed test dependencies in any Objective-Holdings repository) and, by the owner's decision of 2026-12-06
(spec issue OpenTransport-archive#87), `JsonSchema.Net`, `JsonPointer.Net` and `Json.More.Net`. It needs no secret.
`dotnet Scripts/BannedTerms.cs --self-test` checks the matcher. Pub packages are not NuGet ids and are not scanned;
the only .NET project here is the loopback test host under `packages/open_transport_websocket/test/host`.

Banned terms: `Scripts/BannedTerms.cs` fails when a tracked file mentions a term that must never ship
here. The pattern is not stored in the repository: set `OT_BANNED_TERMS` to a regular expression in your
own environment before you run it. Without `--packages` the script runs the package check first and then the term
scan (exit 2 when the pattern is not set and no package was found).
