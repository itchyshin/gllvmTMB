# After Task: pool `indep(common = TRUE)` on the cluster slots (#2083)

**Branch**: `cursor/cluster-indep-common-fd65`
**Date**: `2026-12-11`
**Roles (engaged)**: Gauss, Boole, Curie, Rose, Fisher

## 1. Goal

`indep(..., common = TRUE)` and `scalar()` are documented to tie every trait to one shared variance at the grouping they name. The unit and unit_obs slots already do that with a TMB map. On `cluster` and `cluster2` the flag was accepted and then ignored, so the fit matched default `indep()` (one free variance per trait) with no warning. This slice applies the same map on those two slots for families that already accept the term, and leaves the multinomial refusal in place.

## 2. Implemented

A cluster-slot `indep()` or `scalar()` term with `extra$common` sets `diag_species_common`. A cluster2-slot term sets `diag_cluster2_common`. When the slot is in use, the map is `factor(rep(1L, n_traits))` on `theta_diag_species` or `theta_diag_cluster2`. The C++ vectors stay length `n_traits`, so every trait shares one SD and `extract_Sigma()` reports that value on the diagonal. `logLik()` counts one free parameter because `opt$par` drops the tied copies. A diagonal already claimed by the unit tier is not pooled again on the species slot.

Default `indep()` on those slots is unchanged (no map, three free parameters on the issue's three-trait data). The unit-slot pool is unchanged. Multinomial still aborts with `gllvmTMB_multinomial_structured_not_admitted`.

## 3. Files Changed

- `R/fit-multi.R` — detection and the two maps.
- `tests/testthat/test-issue-2083-cluster-indep-common.R` — new regression.
- `R/multinomial-fence.R`, `tests/testthat/test-multinomial-fence.R` — comments only. Admission is unchanged.
- `NEWS.md` — 0.9.2 bullet with the scope boundary in plain language.
- `docs/design/123-multinomial-structured-surface.md` — the cluster `common = TRUE` row stays blocked for multinomial; the evidence sentence now says non-multinomial families pool.
- `docs/design/35-validation-debt-register.md` — FAM-20F stays `partial`; RE-08 and RE-11 record the point-estimate regression. No status flip.
- `docs/dev-log/check-log.d/2026-12-11-issue-2083-cluster-common.md`
- This after-task report.

No roxygen, Rd, vignette, README, or `src/` file changed. No example file needed a convention cascade.

## 3a. Decisions and Rejected Alternatives

Decision: reuse the unit-tier TMB map and leave the template alone. Rationale: `sd_q` and `sd_c2` are already length `n_traits` in `src/gllvmTMB.cpp`, and `extract_Sigma()` reads those reported vectors. Rejected: a C++ change, a new export, or a warning-only refusal for non-multinomial families. The documented behaviour is the pool, and the map implements it without moving other models. Confidence: high; the regression pins the unpooled cluster fit and the pooled unit fit to the issue's numbers within `1e-5`.

Decision: leave Wald and profile bounds for `Sigma` at cluster/cluster2 as they are when one free parameter cannot be aligned to `n_traits` diagonals. Those bounds stay missing. Interval calibration is stated as partial in NEWS.

## 4. Checks Run

See `docs/dev-log/check-log.d/2026-12-11-issue-2083-cluster-common.md` for the commands and counts. Summary: install exit 0; new file PASS 3 / FAIL 0 / SKIP 0; scalar collapse PASS 6; cluster rename PASS 7; cluster2 rename PASS 5 / SKIP 1 (heavy); multinomial fence PASS 35; extract_Sigma PASS 9; two-psi unit/cluster PASS 1. Threads were `OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`, `TMB::openmp(1)`.

Stale-wording scan (no hits that still say the cluster map is missing):

    rg -n "diag_species_common|diag_cluster2_common" R/fit-multi.R docs/design/35-validation-debt-register.md docs/design/123-multinomial-structured-surface.md

Open-PR duplicate search before the draft: `repo:itchyshin/gllvmTMB is:open 2083` and `repo:itchyshin/gllvmTMB is:open cluster common indep` both returned 0. `origin/main` was `0e60c077003aec9b3b138ace1e6bfd416ac72031`. Shared-rule files had no commits in the six hours before the design-doc edits.

## 5. Tests of the Tests

The new file is the regression for the bug. On the patched package the cluster and cluster2 `common = TRUE` diagonals are constant, `scalar()` matches that fit, default `indep()` still has an unequal diagonal and three free parameters, the unit pool is unchanged, and multinomial errors with the existing class. The first execution failed only because `expect_equal` compared a named diagonal to an unnamed vector; the numbers already matched the issue pins (`logLik` `-36.21202847614317` and the three unpooled SDs, and the unit pool `0.298847606946693`). The comparison now drops names. A separate install of unpatched `main` was not repeated; the scout's measurement on `0e60c0770` is the pre-fix record those assertions reject.

## 6. Consistency Audit

Rose, narrow pass on the surfaces this slice touched. NEWS states what is in (the pooled point estimate on non-multinomial families that already fit `indep()` on those slots), what is partial (interval calibration), and that multinomial still refuses. No register code, no `4 x 5` grid, no new export name. `?indep` already documents `common` as one shared variance at the grouping tier; that roxygen block was left as written. FAM-20F status is still `partial`.

## 7. Roadmap Tick

N/A. No `ROADMAP.md` row was changed.

## 7a. GitHub Issue Ledger

Inspected [#2083](https://github.com/itchyshin/gllvmTMB/issues/2083). Not commented. Not closed. The draft PR title uses `refs #2083`.

## 8. What Did Not Go Smoothly

`graft` is not installed in this environment and there is no `graft/` index, so the code was located by search. The first `fs` install failed until `libuv1-dev` was present; `testthat` and `pkgload` then installed. `skip_on_cran()` hid the fence and Sigma files until `NOT_CRAN=true`. The heavy nbinom2 unit file and one cluster2 cell stayed skipped. The full `devtools::test()` suite was not run.

## 9. Team Learning (per AGENTS.md Standing Review Roles)

Gauss: the map ties the existing length-`n_traits` SD vector. The template and the random-effect draws are unchanged.

Boole: `indep()` and `scalar()` still parse the same way. The cluster and cluster2 arguments are unchanged.

Curie: the regression uses the issue's seed and pins the two paths that must not move. Heavy recovery cells were not reopened.

Rose: the NEWS boundary matches the register notes. No covered flip.

Fisher: the evidence is a point estimate and a parameter count. It is not a coverage study.

## 10. Known Limitations And Next Actions

`tidy()` lists the pooled cluster SD once per trait (equal values) and still does not list cluster2 variance components. `confint()` leaves cluster and cluster2 Sigma bounds missing when the free-parameter count is not one per trait. A phylogenetic-signal profile that requires `length(theta_diag_species) == n_traits` still stops when the cluster variances are tied. Those are existing guards, not a new API. Interval calibration for the pooled cluster variance remains unestablished.
