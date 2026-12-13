---
name: ot-review-security
description: Security review of wire parsing, limits, exact-number handling and native interop code in this repo. Runs on a different model from the quality review.
---

# Security review

Run on the strongest available model, and always for changes to: any parser of untrusted bytes
(MessagePack, JSON numbers, frames, varints, capsules), limits and fairness, certificate validation,
authentication, and native interop (`dart:ffi`, native assets, handles and their lifetimes).

Check: every length is bounded before allocation (a number token is checked against its kind's
bound before it is parsed; an exponent is saturated before it becomes a power); every parser
refuses malformed input rather than guessing and never maps a refused form to null or a default;
a refusal is a returned `WireReason`, so hostile input cannot become an exception storm; no
integer is held in a `double`; no certificate or hostname check is disabled or weakened (a test
certificate is pinned, never trusted blindly); secrets never appear in logs, errors, URLs or test
fixtures; handles and native memory outlive every native use and are released on every path
(including cancellation); no stringly-typed security decisions. A finding names the bytes or state
that triggers it, with a concrete fix. Findings, rounds and merging: `AGENTS.md`, "Findings are
fixed, not deferred".
