# After Task: refresh extra starts for Gaussian second-covariance fits

**Branch**: `cursor/issue-2293-restart-basin`
**Date**: `2026-12-30`
**Roles (engaged)**: Curie, Fisher, Rose

## 1. Goal

Refresh draft PR #2311 against current `main`, keep #2300's ten-start
rule, and apply the review fixes for the extra second-term starts.
Default `n_init` stays 3 except where `main` already raises it.

## 2. Implemented

`origin/main` was merged with a normal merge commit. The conflict in
`R/fit-multi.R` kept main's `n_init` block and layered the extra
starts on top.

The unique-SD start now uses `log(sd(y_k)) - 6`. At most five
`unique_k` starts run, chosen from the traits with the smallest
uniqueness share at the best fit from the existing starts. Those
extra starts are added once after the ordinary restart set.
`gllvmTMBcontrol(second_term_starts = FALSE)` restores main's starts.
When a `unique_k` start wins, a non-finite unique variance or a
Hessian that is not positive definite is reported as `boundary`
through the existing Heywood fields.

The restart loop is a `while()` so the extra labels can be appended
after the ordinary starts. A failed restart now advances the loop
index; without that increment the all-restarts-failed path retried
the same start forever.

On the seven issue examples, default `n_init = 3` still reaches the
`n_init = 20` objectives. `second_term_starts = FALSE` returns the
ordinary four-start set and the pre-PR objectives.

| Model | Seed | Before / off | After | `n_init = 20` target |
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
Off-switch start count was 4 on every row; the extra-start fits used 9.

## 3. Files Changed

- `R/fit-multi.R`, `R/init-warmstart.R`, `R/gllvmTMB.R`
- `man/gllvmTMBcontrol.Rd`, `NEWS.md`
- `tests/testthat/test-restart-basin-2293.R`
- `tests/testthat/test-gllvmTMBcontrol.R`
- `dev/restart-basin-timing/run.R`
- this after-task report and the matching `check-log.d` fragment

## 3a. Decisions and Rejected Alternatives

- Decision: keep main's #2300 ten-start rule and add extra starts only
  for ML Gaussian fits with a second covariance term. Rejected:
  taking the PR side of the `n_init` conflict.
- Decision: cap unique starts at five, chosen by uniqueness share
  after the ordinary starts. Rejected: one unique start per trait.
- Decision: `second_term_starts = FALSE` restores main's restart set.
  Default remains the extra-start behaviour of this PR.

## 4. Checks Run

Completed with `OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`,
`TMB::openmp(1)`, and `R_LIBS=/home/ubuntu/R/library`:

- `tests/testthat/test-restart-basin-2293.R`: FAIL 0 / PASS 30
- `tests/testthat/test-stage39-multi-start.R`: FAIL 0 / PASS 15, WARN 1
- `tests/testthat/test-svd-start-1331.R`: FAIL 0 / PASS 27
- `tests/testthat/test-restart-selection-1335.R`: FAIL 0 / PASS 15, SKIP 1, WARN 3
- `tests/testthat/test-gllvmTMBcontrol.R`: FAIL 0 / PASS 61
- `tests/testthat/test-gaussian-curvature.R`: FAIL 0 / PASS 146
- `devtools::document()`: regenerated `man/gllvmTMBcontrol.Rd`; unrelated
  Rd churn from the local roxygen was discarded
- `pkgdown::check_pkgdown()`: failed on missing topic `calibrated_confset`,
  which is already absent from `_pkgdown.yml` on this checkout
- T = 4 timing smoke:
  `Rscript --vanilla dev/restart-basin-timing/run.R 4`

```
T,seed,old_sec,new_sec,old_nll,new_nll,n_starts_old,n_starts_new
4,1,3.297,18.889,522.435544,522.435544,4,9
4,2,1.974,4.092,546.162815,546.162815,4,9
4,3,1.535,3.359,527.212543,527.212543,4,9
```

Not run: full `R CMD check`, full `devtools::test()`, article builds.

Stale-wording scan:

```
rg -n "unique log-SD set to -6|unique1.*uniqueT|second_term_starts" R man NEWS.md tests/testthat/test-restart-basin-2293.R
```

The old `-6` unique start remains only as the scale-relative offset
`log(sd(y_k)) - 6`. `second_term_starts` is documented in roxygen, Rd,
NEWS, and tests.

## 5. Tests of the Tests

- `#2300 small simple Gaussian fits still use ten default starts`
  fails if the merge drops main's ten-start rule.
- `#2293 second_term_starts = FALSE matches the ordinary restart set`
  fails if the off switch still adds `split_svd` or `unique_k`, or if
  the objective leaves 773.485.
- `#2293 extra starts are added once and capped at five unique starts`
  fails if unique starts grow with `n_init` or exceed five at T = 10
  or 20.
- `#2293 unique starts stay scale-equivariant when one trait is multiplied by 1000`
  fails if the unique start ignores the trait's response SD.

## 6. Consistency Audit

- `rg -n "small_data_starts" R/fit-multi.R`: the #2300 call is present.
- `rg -n "second_term_starts" R/gllvmTMB.R man/gllvmTMBcontrol.Rd NEWS.md`:
  the off switch is on the control, help, and NEWS surfaces.
- Reader-facing NEWS and Rd carry no register codes.

## 7. Roadmap Tick

N/A. This draft leaves #2293 open.

## 8. Known Limitations

The full T = 4, 10, 20 timing table is for Totoro. `ade4` was not
installed here, so the student() restart-selection test skipped.
This PR leaves #2293 open.
