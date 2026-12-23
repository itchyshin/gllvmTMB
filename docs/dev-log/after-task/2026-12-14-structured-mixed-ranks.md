## 1. Goal

Compare covariance ranks for models with both Gaussian and Poisson traits.

## 2. Implemented

The named selector fits the native mixed family list, audits the long
cells and retains the fitted model, score and eligibility of each rank
pair.

## 3a. Decisions and Rejected Alternatives

The Gaussian traits have one residual SD. The Poisson traits use the log
link. The comparison holds the grouping and phylogenetic kernel fixed
and uses the native Laplace likelihood.

## 4. Files Touched

The structured selector, its focused tests, the manual and the rank
tutorial describe the mixed response case.

## 5. Checks Run

Commit `7834675ed` passed 583 assertions with three legacy skips.
All six candidates qualified on the mixed fixture with 400 observations.
The selected ranks were (0,2) by cell BIC and (1,1) by AIC and group BIC.

## 6. Tests of the Tests

The fitted response audit rejects a changed native family or link.
The missing policies are checked on a masked mixed response. The
portable driver reproduces the archived native rank table.

## 7a. Issue Ledger

The [check log](../check-log.d/2026-12-14-structured-mixed-ranks.md)
records the suite, fit and cross-language checks.

## 8. Consistency Audit

An independent Astra 6.3 High review checked the paired likelihood
calculation and the rank choices on the common fixture.

## 9. What Did Not Go Smoothly

The first port partially matched the scalar family audit field against
the per-cell vector. Exact name lookup restored the native comparison.

## 10. Known Residuals

Julia and R use different optimizer checks and can find different
likelihood values from separate starts. The paired grid checks the
same data and scoring conventions.

## 11. Team Learning

Cell-level checks also need exact field names when related scalar and
vector fields are present in the same fit.

## 12. Cross-Product Coverage

The check covers Gaussian identity and Poisson log traits with fixed
kernels, trait intercepts and replicated units. This checkpoint
does NOT cover mixed blocked CV, other family combinations or rank recovery.
