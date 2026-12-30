# After Task: confint fixed-effect bootstrap refusal

**Branch**: `cursor/1213w9-2073-confint-bootstrap`
**Date**: `2026-12-13`
**Roles (engaged)**: Ada, Boole, Pat

## 1. Goal

`confint(fit, method = "bootstrap")` on fixed effects returned the Wald interval, printed one note, and ignored `nsim` and `seed`. Issue #2073. The matrix had no method tag.

## 2. Implemented

That call now stops with class `gllvmTMB_fixef_bootstrap_not_implemented`. The message names `method = "wald"` and `method = "profile"`, and points at `parm = "Sigma_unit"` for a covariance-matrix bootstrap. The same refusal covers direct variance and dispersion parameters (`sigma_eps`, and the `b_fix[k]` labels) that fell through to the same branch.

No likelihood, formula, or export signature changed. `method = "wald"` and `method = "profile"` on this path are the same code as before. Sigma, Lambda, and derived-target bootstrap dispatch returns before this branch.

## 3. Files Changed

- `R/z-confint-gllvmTMB.R` — abort instead of the Wald fallback
- `man/confint.gllvmTMB_multi.Rd` — the same two sentences as the roxygen
- `tests/testthat/test-issue-2073-confint-bootstrap.R` — regression
- `NEWS.md` — one bullet under 0.9.2
- `docs/dev-log/check-log.d/2026-12-13-2073-confint-fixef-bootstrap.md`
- this report

No README, article, or validation-debt edit. The register row for bootstrap intervals stays on the Sigma path.

## 3a. Decisions and Rejected Alternatives

Decision: refuse (issue option 1), with the class name the issue suggested.

Rationale: a script that asked for a bootstrap was receiving a Wald interval. Returning nothing for a method that did not run matches the withdrawn profile routes.

Rejected: implement a simulate-and-refit bootstrap (option 2). That is a new estimator and needs a recovery study. Rejected: keep the fallback and tag the matrix (option 3). The interval would still be Wald under a bootstrap request.

## 4. Checks Run

R 4.6.2, `testthat::test_local()` (compiles via pkgload):

- `test-issue-2073-confint-bootstrap.R`: FAIL 0 / WARN 0 / SKIP 0 / PASS 38
- `test-confint-bootstrap.R`: FAIL 0 / WARN 0 / SKIP 7 / PASS 0 (heavy gate; Sigma bootstrap not re-run)
- `count_bare_aborts("R")`: 770, equal to the ratchet ceiling
- `bash tools/check-reader-surface.sh`: PASS

Stale-wording scan: `rg -n 'Bootstrap on fixed effects is not implemented' R tests man NEWS.md` — no hits.

Not run: full `devtools::test()`, `devtools::check()`, pkgdown, three-OS CI.

## 5. Tests of the Tests

The new test fits the issue's Gaussian `latent(..., unique = FALSE)` model at n = 40 and p = 3. It requires the bootstrap call to error with the new class, to name `wald` and `profile`, and to return in under five seconds at `nsim = 200`. On the previous source that call returned a matrix, so the class assertion fails. Wald for one term is checked against the full Wald matrix.

## 6. Consistency Audit

`confint` roxygen and `man/confint.gllvmTMB_multi.Rd` both say the fixed-effect and direct-parameter bootstrap stops. Sigma bootstrap wording is unchanged. The bare-abort ratchet did not move.

## 7. Roadmap Tick

N/A. No roadmap row changed.

## 7a. GitHub Issue Ledger

Inspected #2073 (open). No comment posted. The issue stays open for the maintainer. Related closed reports named in the issue (#1398, #586) were not edited.

## 8. What Did Not Go Smoothly

`graft` is not installed on this machine, so the confint branch was found by search. The bug was confirmed from the `cli_inform` fallback on `origin/main` before the edit. The live pre-fix fit was not re-run after the source was changed; the new test is the check that the call no longer returns a matrix.

## 9. Team Learning

Boole: `method = "bootstrap"` stays in `match.arg`, and the fixed-effect branch refuses it by name, so Sigma and derived targets keep their own bootstrap. Pat: the error names `wald` and `profile`, and a covariance example (`parm = "Sigma_unit"`).

## 10. Known Limitations And Next Actions

A parametric bootstrap for fixed effects is still not implemented. Profile and Wald on this path are unchanged, including their existing coverage limits.
