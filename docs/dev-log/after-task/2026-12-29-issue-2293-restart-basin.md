# After Task: extra starts for Gaussian fits with a second covariance term

**Branch**: `cursor/issue-2293-restart-basin`
**Date**: `2026-12-29`
**Roles (engaged)**: Curie, Fisher, Pat, Rose

## 1. Goal

Issue #2293 reports that some Gaussian models with an observation-level
`latent()` term and a phylogenetic or kernel term stop 5 to 23
log-likelihood units above the optimum that `n_init = 20` finds. All
default restarts can agree, and every fit reports convergence code 0.
The default `n_init` and the default start set stay as they are. This
slice adds diversified starts beside that set and records the measured
objectives.

## 2. Implemented

The default start, the ordinary SVD start, and the jittered restarts
all begin with equal unique SDs and with the second term's loadings at
the identity pattern 0.5. On the issue examples those starts land in
the same inferior basin. Jitter of SD 0.3 does not move which trait's
unique variance collapses, or how the observation-level and
species-level loadings split.

When a maximum-likelihood Gaussian fit has ordinary unique variances
and a second covariance term, the restart loop now also tries:

- `split_svd`: observation-level SVD loadings on the ordinary latent
  block, and a species-level SVD of the residual means on the second
  term's intercept loadings;
- `unique1` ... `uniqueT`: the default start with that trait's unique
  log-SD set to -6.

`n_init` stays 3. The original `initial`, `svd`, and `jitter` labels
are unchanged. The returned fit still keeps the lowest objective, so
an extra start never replaces a better default restart. The
tiny-response SD-units path leaves these extra starts out, because
they are defined in the response's own units and that path already
reruns the ordinary restarts.

On the issue examples, default `n_init = 3` now reaches the
`n_init = 20` objectives:

| Model | Seed | Before | After | `n_init = 20` target |
|---|---|---|---|---|
| `phylo_latent(d = 1)` | 1 | 773.485 | 764.549 | 764.549 |
| `phylo_indep()` | 1 | 788.881 | 782.257 | 782.256 |
| `phylo_indep()` | 2 | 790.200 | 783.002 | 783.002 |
| `phylo_latent(1 + x, d = 1)` | 1 | 737.234 | 714.011 | 714.011 |
| `phylo_latent(1 + x, d = 1)` | 2 | 773.104 | 750.146 | 750.146 |
| two `kernel_latent(d = 1)` terms | 1 | 755.701 | 750.715 | 750.715 |
| species `indep()` | 1 | 816.016 | 806.523 | 806.522 |

Negative log-likelihood; lower is better. Every fit used
`OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`, and `TMB::openmp(1)`.

## 3. Files Changed

- `R/init-warmstart.R`: helpers that apply the extra starts.
- `R/fit-multi.R`: gate, labels, and restart loop.
- `R/gllvmTMB.R` and `man/gllvmTMBcontrol.Rd`: `n_init` help.
- `tests/testthat/test-restart-basin-2293.R`: default `n_init` and
  ordinary-latent labels stay put; two issue examples recover the
  better optimum.
- `docs/dev-log/after-task/2026-12-29-issue-2293-restart-basin.md`
- `docs/dev-log/check-log.d/2026-12-29-issue-2293-restart-basin.md`

Not touched: `NEWS.md`, `AGENTS.md`, `.github/`,
`docs/dev-log/check-log.md`. No formula, likelihood, or family change.

## 3a. Decisions and Rejected Alternatives

- Decision: add extra labelled starts without changing `n_init` or
  replacing `initial` / `svd` / `jitter`. Rationale: issue option 1,
  and the same pattern as the #1331 SVD start. Rejected: raising the
  default `n_init`, which is a decision for the maintainer.
- Decision: keep both unique-zero starts and the split SVD start.
  Unique-zero starts recovered most issue examples. Seed 2 of
  `phylo_latent(1 + x)` needed the split SVD start (750.146); the
  best unique-zero start there was 750.550.
- Decision: leave extra starts off the tiny-response SD-units path.
  That path is #2050's contract, and the 2050 tests still pass.

## 4. Checks Run

```
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
```

Issue-example fits on the installed package after the change: the
table in section 2.

```
NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file(...)'
```

| File | Result |
|---|---|
| `tests/testthat/test-restart-basin-2293.R` | FAIL 0 / PASS 10 |
| `tests/testthat/test-stage39-multi-start.R` | FAIL 0 / PASS 15 |
| `tests/testthat/test-svd-start-1331.R` | FAIL 0 / PASS 27 |
| `tests/testthat/test-restart-selection-1335.R` | FAIL 0 / PASS 15, SKIP 1 (`ade4` missing) |
| `tests/testthat/test-svd-start-runaway-1713.R` | FAIL 0 / PASS 18, SKIP 1 (`psych` missing) |
| `tests/testthat/test-gllvmTMBcontrol.R` | FAIL 0 / PASS 57 |
| `tests/testthat/test-sigma-eps-autosuppress-floor-2050.R` | FAIL 0 / PASS 105 |

`roxygen2::roxygenise()` regenerated `man/gllvmTMBcontrol.Rd`. Unrelated
Rd and NAMESPACE churn from a newer roxygen2 was reverted.

`pkgdown::check_pkgdown()`: no problems found.

Not run: full `R CMD check`, full `devtools::test()`, article builds.

Stale-wording scans on the touched reader-facing files:

```
rg "\\bS_B\\b|\\bS_W\\b|\\\\bf S" R/fit-multi.R R/init-warmstart.R R/gllvmTMB.R man/gllvmTMBcontrol.Rd tests/testthat/test-restart-basin-2293.R
rg "in prep|in preparation" R/gllvmTMB.R man/gllvmTMBcontrol.Rd
rg "FAM-|FG-|MIX-|EXT-" man/gllvmTMBcontrol.Rd
```

No new hits in the changed help or tests. Existing `meta_known_V` and
`gllvmTMB_wide` mentions in `R/gllvmTMB.R` were already there.

## 5. Tests of the Tests

The two recovery tests are failure-before-fix checks: on `main` the
same issue generator stops at 773.485 and 773.104. The first test is
a boundary check that ordinary `latent()` restarts and default
`n_init = 3` stay unchanged.

## 6. Consistency Audit

- `rg -n "n_init = 3L" R/gllvmTMB.R`: default remains 3.
- `rg -n "split_svd|unique_zero|second_term_starts" R tests/testthat/test-restart-basin-2293.R`:
  helpers, gate, and tests agree on the extra labels.
- Ordinary `latent()` Stage 39 labels remain
  `initial`, `svd`, `jitter`, `jitter`.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

Inspected #2293 (`gh issue view` / GitHub issue API; no comments).
Searched open PRs for 2293: none. This slice leaves #2293 open.

## 8. What Did Not Go Smoothly

The first draft of the test generator omitted `lat <- runif(N)` from
the issue example. That shifted the random-number stream, so the
recovery tests fitted a different data set and failed. Restoring that
draw made the tests match the issue objectives.

`pkgdown` needed fontconfig, freetype, harfbuzz, fribidi, and pandoc
before `check_pkgdown()` could run.

## 9. Team Learning

- Curie: pin the issue generator exactly, including unused draws that
  only advance the seed.
- Fisher: agreement among the original default restarts is still not
  proof of the best optimum; the help now says so.
- Pat: `restart_history` now shows `split_svd` and `unique1` ...
  `uniqueT` on these Gaussian fits, so a reader can see which start
  won.
- Rose: do not let a newer roxygen2 rewrite unrelated Rd files in the
  same slice.

## 10. Known Limitations And Next Actions

- Extra starts add one optimisation per trait, plus the split SVD
  start, on the gated Gaussian models. `n_init` is unchanged; wall
  time is not.
- The gate also covers spatial terms. The issue found no spatial gap
  on this design; extra starts there can only keep a lower objective.
- Other families, `d > 1`, and standard-error fits were not measured.
- Agreement among extra starts is still not a coverage certificate.
- Whether to raise default `n_init` remains a maintainer decision.
  This PR leaves #2293 open.
