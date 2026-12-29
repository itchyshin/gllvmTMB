# After Task: warn when a covariance term has too many parameters

**Branch**: `claude/covariance-parameter-count` (from `main` at `becece83f9`)
**Date**: `2026-12-29`
**Roles (engaged)**: Ada

## 1. Goal

Some models have more covariance parameters than any data could determine, and some of those fits passed every check in `check_gllvmTMB()`. The maintainer approved a warning, after the rule had been tested on the untested cases.

## 2. Implemented

`check_gllvmTMB()` has new `covariance_parameters_*` rows for the unit, unit-observation and phylogenetic terms. Each compares the free parameters of one term with `p(p + 1)/2`, the number of distinct entries in its covariance matrix. For Gaussian data with one row per trait and unit and equal weights, the residual variance is counted with the unit term.

## 3. Files Changed

`R/diagnose.R`, `man/check_gllvmTMB.Rd`, `NEWS.md`, `tests/testthat/test-covariance-parameter-count.R`, and the evidence in `dev/covariance-parameter-count/`.

## 3a. Decisions and Rejected Alternatives

The first proposal counted all covariance parameters in the model against one limit. It was wrong for models with a second covariance term or random slopes: in a pilot it would have warned on 16 of 16 such fits, none of which had a flat direction. Counting each term separately follows from the algebra, because the likelihood depends on a term's parameters only through its covariance matrix.

A unit term with latent-score predictors is not counted, because its loadings also enter the mean. The warning appears in `check_gllvmTMB()` and not when the model is fitted.

## 4. Checks Run

112 simulated fits, 28 kinds of model with four data sets each (`dev/covariance-parameter-count/`). A flat direction means a smallest scaled Hessian eigenvalue below 0.001.

| New check | Fits | With a flat direction | Passed every earlier check |
|---|---|---|---|
| Warns | 48 | 42 | 12 |
| Passes | 64 | 0 | not counted |

The six warned fits without a flat direction were all flagged by earlier checks too.

- Full test suite, 1,101 files: 49,557 checks pass. In that run two files failed, `test-gapclose-parity-ledger.R` and `test-interval-calibration-ci09.R`, because the test copy had no git history. Rerun from a real git clone, both pass on `main` and on this branch.
- `R CMD check` (Linux, tests and vignettes left out): no errors. Its one warning, undeclared `cluster` and `survival` in the tests, is also on `main`.

## 5. Tests of the Tests

The tests cover both sides of the limit, one and two rows per unit, a second covariance term, a Poisson model, a phylogenetic term, latent-score predictors and unequal weights.

## 6. Consistency Audit

The help page matches roxygen's output for this topic.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

No issue opened or closed.

## 8. What Did Not Go Smoothly

The rule first proposed to the maintainer was too simple. Testing it on other models before building it showed this.

## 9. Team Learning

`latent()` on the `cluster` grouping, without a phylogenetic term, is fitted without its loadings and without a message. This was noticed here and is not fixed here.

## 10. Known Limitations And Next Actions

Kernel, spatial, temporal and random-slope terms are not counted. A pass does not show that a model is well estimated: with fewer units than traits the count can pass while other checks warn.
