# After Task: communality and Heywood detection with a shared residual variance

**Branch**: `claude/communality-unique-false-2289-1228`
**Date**: `2026-12-28`
**Roles (engaged)**: Ada, Rose

## 1. Goal

Fix #2289. A Gaussian `latent(..., unique = FALSE)` fit on `survival::pbc`
returned a communality of 1 for all nine traits, and `gllvmTMB_diagnose()`
called a Heywood case healthy.

## 2. Implemented

- `extract_communality()` adds `sigma_eps^2` to the denominator of a Gaussian or
  lognormal trait when it is that trait's unique variance at the requested tier:
  no Psi there, one row per trait and group, and loadings of reduced rank.
- A uniqueness below 0.001 in such a fit gives
  `fit_health$convergence_status = "boundary"` and a `boundary_params` row
  `uniqueness_<trait>` of kind `heywood`.
- `check_gllvmTMB()` has a `near_zero_uniqueness_unit` or
  `near_zero_uniqueness_unit_obs` row for these fits, and `gllvmTMB_diagnose()`
  turns a warning there into a hint that names the trait.
- `gllvmTMB_diagnose()` prints each distinct extractor note once.

## 3. Files Changed

- `R/extractors.R`, `R/diagnose.R`, `man/extract_communality.Rd`
- `R/unique-keyword.R`, `man/diag_re.Rd` (one sentence)
- `vignettes/articles/covariance-correlation.Rmd` (one passage that said "all = 1")
- `tests/testthat/test-issue-2289-communality-unique-false.R` (new)

## 3a. Decisions and Rejected Alternatives

With repeated observations the communality stays at 1. There `sigma_eps^2` is
variance within units, and adding it would make `unique = FALSE` disagree with a
`unique = TRUE` fit whose Psi is zero. Adding it to every `unique = FALSE` fit
was rejected for that reason.

The cut-off of 0.001 matches GLLVModels.jl PR 1297, and the `boundary` status was
decided on 18 November 2026 for all four packages. The cut-off is a convention
and has not been calibrated by simulation.

`boundary_flags` is unchanged because it also triggers the automatic warm
restart, so a new flag there would change estimates. `extract_Sigma()` is
unchanged too: without Psi it still returns `Lambda Lambda^T` with its note.

## 4. Checks Run

All on Kohaku in a private library, one thread per process. Counts are in the
pull request.

## 5. Tests of the Tests

Against the unfixed package the new file gave 18 failures, including
communalities of 1, status `converged` and no Heywood hint.

## 6. Consistency Audit

`grep -rnE "communalit" R man vignettes` for statements that a no-Psi
communality is always 1: three places, all corrected.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

Refs #2289. Twin: GLLVModels.jl issue 1284 and PR 1297.

## 8. What Did Not Go Smoothly

`install.packages("roxygen2", lib = <private>)` on Kohaku is routed through
`apt` and ignored `lib`, so roxygen2, rdtools and brew were installed in the
shared system library. They were not used. The help pages were edited by hand
and checked with `tools::checkRd()`.

## 9. Team Learning

On Kohaku never call `install.packages()` for a private install: it writes to
the system library whatever `lib` says. Use `R CMD INSTALL --library=`.

## 10. Known Limitations And Next Actions

- `extract_communality(ci = TRUE, method = "wald")` still refuses fits without
  Psi. `method = "bootstrap"` works.
- There is no fit-time warning. `logLik()` warns through the `boundary` status.
- Phylogenetic, spatial and kernel tiers without Psi are not covered.
- `NEWS.md` was left alone on instruction, so the changed values need an entry.
