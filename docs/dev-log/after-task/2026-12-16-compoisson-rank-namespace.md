# Load the COM-Poisson rank methods with only base R attached

## 1. Goal

Repair namespace loading for the private COM-Poisson selector on the R
package checks' base-only load path.

## 2. Implemented

The `nobs` method's roxygen declaration imports `stats::nobs`. Roxygen
regenerated the single corresponding line in `NAMESPACE`. R already
maps `coef` and `logLik` to `stats` during S3 registration.

Mathematical contract. The slice changes only the namespace import.

## 3a. Decisions and Rejected Alternatives

`stats` is already declared in the package imports. The method keeps
its existing S3 registration and gains the one missing generic.

## 4. Files Touched

- `R/compoisson-rank-structured.R`
- `NAMESPACE`
- `docs/dev-log/check-log.d/2026-12-16-compoisson-rank-namespace.md`
- `docs/dev-log/after-task/2026-12-16-compoisson-rank-namespace.md`

## 5. Checks Run

The installed package loaded, dispatched all three stats methods on the
mock fit, and detached in the base-only process. The focused tests
passed 47 assertions.

The [check log](../check-log.d/2026-12-16-compoisson-rank-namespace.md)
records the base-only failure, namespace generation, mocked method
dispatch and focused tests.

## 6. Tests of the Tests

A fresh `Rscript` process with `R_DEFAULT_PACKAGES=NULL` failed before
the fix against the hash-matched installed library for `354f8423`.
The corrected process uses the same startup configuration and checks
for the original search path before loading and after detaching.

## 7a. Issue Ledger

The private G83 checks reported the namespace warning in R Linux
shards 2 and 4 at `354f8423`. No tracker change was involved.

## 8. Consistency Audit

The regenerated namespace differs by one import. The R method bodies,
compiled sources, generated help, and tutorial content retain their
previous revisions. `stats` remains an existing dependency in
`DESCRIPTION`. Roadmap tick is inapplicable for the import repair.

## 9. What Did Not Go Smoothly

The previous focused tests ran in a default R session. The attached
`stats` package masked the missing namespace import until the package
check loaded under a base-only search path.

## 10. Known Residuals

The coordinator owns the full R package rerun and the original Linux
failure receipts. This slice verifies loading and method dispatch on the
local R installation.

## 11. Team Learning

Memory receipt: Used a clean base-only session for both the negative and
positive namespace controls. Golden Set: The mock rank fit checks the
three exact S3 registrations without running the rank grid.

## 12. Cross-Product Coverage

Covers: base-only namespace loading and `nobs`, `logLik` and `coef`
dispatch for the private R COM-Poisson fit class.

Does NOT cover: the full package suite on Linux, additional models,
or public deployment.
