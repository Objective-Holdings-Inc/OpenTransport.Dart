# Contributing to OpenTransport.Dart

1. Read `AGENTS.md` (the binding contract), `CONTEXT.md` (vocabulary) and `DESIGN-LOCK.md`
   (decisions that change only with the owner's say-so). Before your first commit in a clone or worktree, run
   `git config user.email noreply@objective.holdings` (keep your configured name).
2. Build and test: `dart pub get`, `dart format --set-exit-if-changed .`, `dart analyze --fatal-infos .`,
   then `dart test` in `packages/open_transport` (and the dart2wasm run of the vector runner, see `README.md`).
3. Every public member is documented; `dart doc` is part of the gate.
4. Behaviour that two languages must share starts as a change to the `OpenTransport` spec repo.
5. Reviews are done by maintainers and their review agents; there is no automated review bot.
   A change merges after the local gates are green and the review ledger approves it.
6. Licence: MIT. By contributing you agree your contribution is MIT-licensed.

Banned terms: `Scripts/BannedTerms.cs` fails when a tracked file mentions a term that must never ship
here. The pattern is not stored in the repository: set `OT_BANNED_TERMS` to a regular expression in your
own environment before you run it.
