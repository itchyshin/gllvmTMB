# Structured latent-rank preview

2026-12-14. Base revision `be3e29176`.

## 1. Goal

Deliver a gllvmTMB draft of the multi-source selector on current main with
executable examples shared with the Julia preview.

## 2. Implemented

`select_lv()` accepts named rank vectors and an explicit criterion. It
holds omitted ranks fixed, retains failed candidates, and reports ties
and selection status. The tutorial walks through Gaussian and grouped
binomial grids, including a deliberately incomplete Gaussian grid.
The Poisson path now rejects a trait with no observed positive count
before fitting. The help and tutorial describe the distinct eligibility
checks for the legacy and structured selectors. Validation register
MS-03 records the bounded structured evidence.

## 3a. Decisions and Rejected Alternatives

The draft uses the structured code from `f6bc04aee` and the public
routing from `d492b3b90`. The legacy implementation on main remains the
reference. Its saturation and print changes are under separate review.

## 4. Files Touched

- `R/select-lv.R`, `R/select-lv-structured.R` and `man/select_lv.Rd`
- `tests/testthat/test-select-lv-public-structured.R` and
  `tests/testthat/test-select-lv-structured.R`
- `vignettes/articles/model-selection-latent-rank.Rmd` and the
  `inst/extdata/examples/structured-rank-*.csv` fixtures
- `docs/design/35-validation-debt-register.md` and
  `docs/dev-log/check-log.d/2026-12-14-structured-rank-preview.md`
- This report

## 5. Checks Run

`R CMD INSTALL --no-libs --no-test-load` installed the draft in a
dedicated library. `src/` and `DESCRIPTION` matched the pinned main
revision, and `cmp` verified the compiled library copied from that build.
The test process loaded the installed package through `library(gllvmTMB)`.
The five focused selector files passed 195 assertions with three heavy
legacy checks skipped. A separate two-rank legacy Gaussian run on both
revisions returned identical scores, diagnostics, fields, printed
output, and selected rank (`d = 2`). Elapsed fit times varied.

`rmarkdown::render()` built the tutorial. All four full Gaussian rows
and all six grouped-binomial rows were eligible. Grouped-binomial BIC
selected phylogenetic and ordinary rank one. The short Gaussian run
kept all four failed rows and returned `NULL` ranks.
`pkgdown::check_pkgdown()` found no problems.

## 6. Tests of the Tests

Public tests require an explicit criterion and reject calls that combine
`ranks` and `d_max`. The restricted-optimizer example exercises the case
where every candidate fails. The blocked-score tests exercise a required
fold failure and verify that it cancels selection.
The Poisson regression supplies a trait whose observed count is zero and
whose remaining response is missing. The public route refuses that trait
before fitting instead of selecting on its boundary likelihood.

## 7. Roadmap Tick

The local draft check is ready for paired review. Package CI and release
decisions remain open.

## 7a. Issue Ledger

The legacy selector originated in closed [issue #1242](https://github.com/itchyshin/gllvmTMB/issues/1242).
The read-only overlap check against PR #2111 at `8e8780d29` found no
text conflicts in the shared R source or help file. PR #2111 includes
the proposed legacy saturation work in PR #1998. No tracker changes.

## 8. Consistency Audit

The help was generated from `R/select-lv.R` with roxygen2. The article and
public tests use the installed entry point. Focused legacy tests cover
defaults, fit refusals, and diagnostic classes.
The after-task structure and evidence-promotion checks passed. The
repository-wide acceptance scan still reports open iSDM response
information and temporal AR(1) gates from other work.

## 9. What Did Not Go Smoothly

Pandoc flagged deprecated math-renderer switches during the article
render and pkgdown check. Both processes exited successfully.

## 10. Known Residuals

The automatic-rank shortcut, mixed response families, and non-Gaussian
predictive scores remain open. The draft does not establish nominal
interval coverage after rank selection.

## 11. Team Learning

Memory receipt: packaging and ownership checks used the current main
worktree and the two pinned donor revisions.

Golden Set: the shared Gaussian and grouped-binomial CSVs are the
executable tutorial fixtures. The Gaussian model equivalence and dense
predictive evidence are recorded in the paired project checkpoints.

## 12. Cross-Product Coverage

Covers: unweighted Laplace information criteria for the documented
Gaussian, Poisson, grouped-binomial and NB2 paths, and the restricted
Gaussian blocked-score path.

Does NOT cover: full package CI, mixed responses, non-Gaussian predictive
scores, rank recovery guarantees, or post-selection interval calibration.
