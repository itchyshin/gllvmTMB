# Copied observations in native long fits (#1951)

## 1. Goal

Stop the copied seventeenth row in #1951 before optimisation and keep repeated observations.

## 2. Implemented

The native long entry point now rejects exact copies when removing those copies would leave unique unit and trait pairs. The error lists up to five row numbers and suggests adding a visit identifier for genuine repeats.

## 3a. Decisions and Rejected Alternatives

Julia pivots rows into a matrix. R fits individual observations, including repeated measurements without a visit column. Rejecting every repeated pair would discard those data. The existing copy detector also checks weights and predictors supplied outside the data.

## 4. Files Touched

- `R/gllvmTMB.R` checks the original long data before the fitter creates grouping columns.
- `tests/testthat/test-w19a-duplicate-unit-trait.R` covers the issue, clean input, a within-unit latent term and Bernoulli trials.
- `tests/testthat/test-exact-copy-rows.R` checks the warning on a two-species design.
- This report records the scope. No examples changed.

## 5. Checks Run

Kohaku ran the nine test files listed in the PR with one OpenBLAS and one OpenMP thread. 936 passed, 0 failed, 7 warnings and 0 skipped in 6m1.815s.

## 6. Tests of the Tests

Before the change the duplicate fit warned and returned a model. The new error expectation failed. The clean control checks convergence, sample size and a finite log likelihood.

## 7a. Issue Ledger

Refs #1951. No change to logLik(), the likelihood, formula syntax or roadmap.

## 8. Consistency Audit

The scan `rg -n 'exact cop|entered twice|copied row' R/gllvmTMB.R NEWS.md man/gllvmTMB.Rd` found an exception to the warning described in NEWS.md. The requested scope excludes NEWS.md and check-log.md. No exported signature, help example or article changed.

## 9. What Did Not Go Smoothly

The first guard rejected a phylogenetic fit with individuals nested in species. Explicit grouping arguments now preserve the warning. The two-Psi refit test exercises this case.

## 10. Known Residuals

Two measurements identical in every supplied field can look like a copy. A visit identifier distinguishes them. The detector skips known sampling covariance, unsupported column types and some mesh inputs. The draft has no merge or three-platform check result. No full package check ran.

## 11. Team Learning

Codex checked the entry path and regression tests. No separate reviewers participated. This changes input validation only, so no new estimator recovery study or public example was needed.

## 12. Cross-Product Coverage

The error does NOT cover wide input, Julia, explicitly grouped designs, models containing binomial trials or stacks with evidence of replication. Rows with different responses remain eligible as measurements.
