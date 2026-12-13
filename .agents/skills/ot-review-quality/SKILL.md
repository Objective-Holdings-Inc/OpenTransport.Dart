---
name: ot-review-quality
description: Quality review of a change in this repo: correctness, tests that prove the change, anti-slop, public API discipline. Use for every PR before merge.
---

# Quality review

Review the diff against `AGENTS.md` and `DESIGN-LOCK.md`. Report findings with file:line, a
concrete failure scenario and the fix. Check, in order:

1. The change does what its description says and nothing more (no scope growth); fixes for
   findings surfaced while making or reviewing it belong to the change (`AGENTS.md`, "Findings are
   fixed, not deferred").
2. New behaviour has a test that fails without the change; the test asserts the one wire form
   and that every other form is refused where a wire form is involved. The shared vectors pass on
   the Dart VM and on dart2wasm, with no case silently skipped (the runner's report shows passed,
   pending-owner, out-of-scope and failed counts).
3. No hack: no swallowed exception, no weakened assertion, no disabled lint or test, no `// ignore`
   comment, no sleep or retry that hides a race, no reflection or `dart:mirrors`, no hard-coded
   path or port, no special case for a vector.
4. Numbers are exact: nothing parses or holds an integer or a decimal through a `double`; a
   conversion to `double` is lossy and named for it; money is never a `double`.
5. Anti-slop: no wrapper whose only job is to forward a call with the same signature; no
   speculative abstraction; the smallest change that matches the existing pattern.
6. Public surface: every public member is documented, `dart doc` and `dart analyze --fatal-infos`
   are clean, and `lib/open_transport.dart` exports exactly the surface the change intends.
7. No product, tenant or personal names anywhere in the diff (`dotnet Scripts/BannedTerms.cs`).
8. Design lock: a change to a locked decision is a lock change (version bump, record, owner quote).

Output: a ledger posted as one COMMENT review (never a GitHub review bot, never Copilot):
APPROVE, or the numbered findings, each with a concrete fix. Rounds and what holds a merge:
`AGENTS.md`, "Findings are fixed, not deferred".
