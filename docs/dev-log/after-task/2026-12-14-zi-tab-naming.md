# Zero-inflated tail-adjusted beta naming

## 1. Goal

Give the zero-inflated cover family the same constructor naming pattern
as `zi_poisson()` and preserve earlier scripts.

## 2. Implemented

Export `zi_tab(delta, link)` and bind the legacy `zitab()` name to the
same function. Both produce the same family payload and runtime ID.
The cutoff, likelihood, and prediction scale are the existing ones.

## 3a. Decisions and Rejected Alternatives

Retain the legacy spelling as a silent alias because users can already
have it in scripts copied from the published tutorial. Keep the runtime
family identifier for saved fits and downstream code.

## 4. Files Touched

The constructor and export live in `R/tab-family.R` and `NAMESPACE`.
Reader documentation is in `NEWS.md`, `man/tab.Rd`, and the
`percentage-cover.Rmd`, `response-families.Rmd`, and
`fit-diagnostics.Rmd` articles. The compatibility fixture is in
`tests/testthat/test-tab-family.R`. This report and the matching
check-log shard hold the verification record.

## 5. Checks Run

The cover test file passed all 33 assertions. The package check and
three article renders passed. See the
[check log](../check-log.d/2026-12-14-zi-tab-naming.md) for commands.

## 6. Tests of the Tests

The identity check rejects a second independent constructor. The paired
fits compare native family IDs, fitted parameters, and log likelihoods.
The documentation scan checks active article examples for the old spelling.

## 7a. Issue Ledger

No GitHub issue was assigned. The naming follows the cover families
introduced in PR #2138.

## 8. Consistency Audit

The new examples use `zi_tab()`. The old name appears in help and NEWS
as a compatibility alias. The family chooser links to the worked cover
example. The diagnostics guide names TAB and ZITAB and directs readers to
the reference for the full support list. Both constructors share the
indexed `tab` help topic. Roadmap tick is N/A.

## 9. What Did Not Go Smoothly

Roxygen regenerated an unrelated help topic. The generated change was
removed from the worktree.

## 10. Known Residuals

The alias work uses the existing native TMB Laplace scope. Broader
mixed-trait ZITAB recovery and interval calibration remain outside
the evidence for this change.

## 11. Team Learning

Rose's consistency checklist caught a stale blanket statement in the
diagnostics guide. The maintained reference now carries the full list
of families with analytic residuals.

## 12. Cross-Product Coverage

This change covers the gllvmTMB R API, help, and articles. It does NOT cover
the Julia twin or other estimators.
