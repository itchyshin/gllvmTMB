# After Task: Response-column coefficient helpers first; live Julia bridge tests

**Branch**: `claude/ri-gt-docs-20261225`
**Date**: `2026-12-25`
**Roles (engaged)**: `Ada / Pat / Rose`

## 1. Goal

Two leftovers. #1277: teach the `*_coef()` helpers first and write down what
replaces each `*_slope()` helper. #1477: bring the live Julia bridge tests in
line with the current GLLVModels.jl.

## 2. Implemented

- The formula keyword grid article teaches `column_coef()`, `phylo_coef()`,
  `animal_coef()`, `kernel_coef()` and `spatial_coef()` first. A new section
  maps each slope helper to the same model in new code and names five
  differences.
- The help pages of both families, `?gllvmTMB`, the reference index and four
  error messages point to the `*_coef()` helpers.
- The slope helpers behave as before and give no warning.
- In `test-julia-bridge.R` both engines are now asked for the same model, on
  data that have the extra variation the tests are about.

Mathematical contract: no likelihood, grammar, family or public argument change.

## 3. Files Changed

- Article and site: `vignettes/articles/api-keyword-grid.Rmd`, `_pkgdown.yml`,
  `NEWS.md`.
- R: `R/column-coef-foundation.R`, `R/animal-keyword.R` (help only);
  `R/brms-sugar.R`, `R/gllvmTMB.R` (help and message text),
  `R/parse-multi-formula.R` (message text).
- Help: the ten slope and coefficient pages and `man/gllvmTMB.Rd`.
- Design: `docs/design/01-formula-grammar.md` (also removes a stale line that
  called `spatial_slope()` not yet built), `130` (section 5.1, the map), `131`,
  `132`, `133`.
- Tests: `test-issue-1277-coef-primary.R` (new), `test-gapclose-signposting.R`
  and its snapshot, `test-julia-bridge.R`.
- Read and left alone: `README.md`, `ROADMAP.md`, `00-vision.md`, `AGENTS.md`,
  `CLAUDE.md` (no slope-helper example), `current-limits.Rmd` and
  `where-does-the-tree-go.Rmd` (already use `*_coef()`). Older NEWS entries are
  history and were not changed.

## 3a. Decisions and Rejected Alternatives

- **No deprecation warning.** #1277 wants the slope helpers soft-deprecated, but
  sets conditions first: formula, likelihood and applied-user review, and a
  stated compatibility period. The reviews have not been done and the period is
  not stated. Also, `phylo_slope(x | species)` and `animal_slope(x | id)` have no
  `*_coef()` form, so someone must decide whether they are to warn.
- **New data in the live tests, not weaker checks.** NB1 counts are drawn from
  NB1 and NB2 counts from NB2: on NB2 counts one NB1 dispersion went to zero and
  had no finite interval. The old counts had no
  overdispersion and the old positive values were evenly spaced, so NB and Gamma
  dispersions ran to their limits and a finite Wald interval does not exist.
  Accepting "unavailable" would have left the interval path untested.
- **Two refusals in R were left in place** although the engine no longer needs
  them; see section 10.

## 4. Checks Run

On Totoro, R 4.6.1, one process per test file:

- 64 test files that name a changed function, article or message: no failures
  except `test-gapclose-parity-ledger.R` (7 failures, 2 errors), which needs git
  history that the server copy lacks; the copy of `main` fails there too.
- After the last wording change in the article, the six files that read articles,
  NEWS or help were run again: no failures.
- `test-julia-bridge.R` with a live engine (Julia 1.10.12, the 25 December server
  copy of GLLVModels.jl): before 1534 passed, 38 failed, 1 error; now 1581
  passed, 2 failed, 0 errors, 0 skipped, in about 8 minutes. The two are the
  capability list (section 10).
- Help regenerated with roxygen2; `NAMESPACE` unchanged. Unrelated differences
  that roxygen2 made in other help files were left out.
- The article's tables were rendered with pandoc and looked at.

Not run: the whole test suite, `R CMD check`, the pkgdown build, Windows, macOS.

## 5. Tests of the Tests

`test-issue-1277-coef-primary.R` on the old article and help: 8 failures (no
table, order, five help pages). It reads the calls from the article's table and
fits both columns, so a wrong row fails. Its test of the differences passes on
the old code as well, because the behaviour did not change.

## 6. Consistency Audit

`rg -n 'warning-free' R man vignettes docs/design`: only design notes 130 to 133
and 01 remain, each still true. `rg -n 'response-column slope grammar' R tests`:
no hits.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

Read: #1276 (its last wording fix is in another branch, commit `eb5454f9c`),
#1277, #1280, #1281, #1477, #2059, PR #1870. Nothing was posted or closed.

## 8. What Did Not Go Smoothly

Two helper runs loaded an old installed copy while the new one was being
installed; they were repeated.

## 9. Team Learning (per AGENTS.md Standing Review Roles)

Pat: a replacement table is only safe if it says to keep `rho = 1`. Rose: a gate
written against one engine version needs a live test that notices when the engine
moves on.

## 10. Known Limitations And Next Actions

- #1277 stays open for the deprecation warning.
- The capability list test in `test-julia-bridge.R` still fails here; commit
  `948e9e170` on `claude/item13-r-20261225` repairs it.
- `engine = "julia"` still refuses two or more Gamma traits without covariates,
  and models without a `latent()` term for most families. The engine commit used
  here fits one Gamma shape per trait, and returned finite converged fits at rank
  0 for NB1 and Poisson. Lifting these refusals needs a decision.
- For NB1 and NB2, `extract_Sigma()` on a Julia fit with the default
  `link_residual = "auto"` returns Lambda Lambda^T without the link residual that
  `engine = "tmb"` adds. The missing piece is on the GLLVModels.jl side; its
  open PR 1498 covers NB2. When that lands, the zero check for NB2 in
  `test-julia-bridge.R` must change.
- One NB1 fit with 3 traits took the engine about 1 second for 60 sites and about
  3 minutes for 120, against 3 seconds with `engine = "tmb"`. The estimates
  agree. The NB1 test data therefore have 60 sites.
