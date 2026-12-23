# Crossed count and beta-binomial rank selection in R

## 1. Goal

Let R users compare latent ranks for crossed fixed kernels with Poisson, NB1,
NB2 and beta-binomial responses, using the workflow Julia documents.

## 2. Implemented

`gllvmTMB()` and `select_lv()` accept crossed named kernels for these four
families with their default links. The rank-selection guide has one example per
family. This follow-up makes crossed NB1, NB2 and beta-binomial selection refuse
incomplete responses, records the beta-binomial BFGS retry on the fit, and
corrects messages that described every crossed model as Gaussian.

## 3a. Decisions and Rejected Alternatives

The retry covers BIC candidates, training folds and the final refit. An
explicit optimizer turns it off. The Julia default was left alone after one fold
was found to stop at a lower optimum: a default change needs its own decision.
Assumptions made without asking: none.

## 4. Files Touched

- `R/fit-multi.R`, `R/gllvmTMB.R`, `R/select-lv.R`, `R/select-lv-structured.R`
- `src/gllvmTMB.cpp`
- `man/select_lv.Rd`, `NEWS.md`
- `inst/extdata/rank-crossed-{poisson,nb1,nb2,betabinomial}.csv`
- `tests/testthat/test-select-lv-crossed-{poisson,nb1,nb2,betabinomial}.R`
- `vignettes/articles/model-selection-latent-rank.Rmd`

## 5. Checks Run

- R 4.6.1 on Totoro, one BLAS and one OpenMP thread, installed package, run
  at `7739db954`. The four crossed files passed 63 assertions: 8 (Poisson), 12
  (NB1), 10 (NB2) and 33 (beta-binomial), with no failures, errors or skips.
  Rerun at `49ab14692` (the head of the rank-guide wording branch, installed
  package, same settings), the four files hold 76 assertions: 16 (Poisson), 12
  (NB1), 15 (NB2) and 33 (beta-binomial), with no failures, errors or skips. The
  Poisson file gained eight after `7739db954` (site-BIC tests) and the NB2 file
  gained five.
- Paired run at `7739db954` in R and `834bc43e3` in Julia: the selected ranks
  agree for all five comparisons, and 69 of 69 numerical checks passed with
  Julia's `Optim.BFGS()` optimizer. With the Julia default optimizer one fold
  score differs by 0.677 (section 10).

## 6. Tests of the Tests

The updated beta-binomial file fails on the previous code: 3 failures and 1
error in 26 assertions. The paired comparison also failed when one Julia
log-likelihood moved by 0.002 and when one fold score moved by 0.01.

## 7a. Issue Ledger

Fixed: silent acceptance of incomplete NB1 and NB2 crossed responses; retry not
recorded; crossed count sections placed after the references; missing news entry.
Deferred: the Julia optimum in section 10.

## 8. Consistency Audit

All `Crossed Gaussian` messages reachable from count families were changed.
The help page, guide and news entry now describe the same retry.

## 9. What Did Not Go Smoothly

An upload carried macOS metadata files into `src/`, the install failed, and the
tests loaded an older installed copy. The runner now stops when an install fails
and checks which library was loaded. An early run also started without an OpenMP
limit and used far too many cores on a shared machine. It was stopped.

## 10. Known Residuals

Right-group beta-binomial CV, ranks `(0, 1)`, second fold: R scores -81.675 and
the Julia default scores -82.352, a difference of 0.677. On the training data
R reaches -224.9379 with its default, BFGS and eight starts. Julia's default
stops at -224.9544 and reports convergence. Julia with `optimizer = BFGS()`
gives the R score on all eight folds. The selected ranks are the same either way.

`man/select_lv.Rd` was edited by hand to match the roxygen comments, because the
test machine has roxygen2 7.3.3 and the package uses 8.0.0.

## 11. Team Learning

Check that a paired comparison covers every fold, not only the selected rank.
Matching selections hid this gap in both guides.

## 12. Cross-Product Coverage

Covers complete-response measured-cell BIC and whole-group blocked CV for ranks
zero and one, with fixed kernels, trait intercepts and trait-specific source
variances. It does NOT cover site BIC, estimated kernels, higher ranks, REML,
AGHQ, observation weights, missing responses for NB1, NB2 or beta-binomial, or
rank-recovery rates. Each family has one simulated example.
