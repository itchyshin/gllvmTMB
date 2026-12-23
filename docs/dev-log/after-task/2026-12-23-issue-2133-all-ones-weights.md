# After Task: all-ones weight matrix on masked wide responses

**Branch**: `cursor/issue-2133-normalise-weights-1223`
**Date**: `2026-12-23`
**Roles (engaged)**: Ada (implementation)

## 1. Goal

Make `normalise_weights()` treat an explicit all-ones weight matrix the same way it already treats scalar weight `1` when the wide response has masked (`NA`) cells (issue #2133).

## 2. Implemented

A scalar `1` was broadcast and then masked, so observed cells kept weight 1. The same unit weights written as a matrix were rejected because the matrix path required every masked response cell to be `NA` in `weights`. An all-ones finite matrix now skips that alignment abort; masked entries are dropped (or set to 0 when `drop_masked = FALSE`) exactly as for the scalar. Non-unit matrices still abort when a masked response cell has a numeric weight. `NA` weights on observed cells are still rejected.

No public API, formula grammar, likelihood, or family change.

## 3. Files Changed

- `R/weights-shape.R`
- `tests/testthat/test-issue-2133-all-ones-weights.R`
- `tests/testthat/test-wide-weights-matrix.R`
- `tests/testthat/test-gapclose-next-steps.R`
- `docs/dev-log/after-task/2026-12-23-issue-2133-all-ones-weights.md`

## 3a. Decisions and Rejected Alternatives

Decision: special-case only a finite all-ones matrix, matching the issue title and the scalar-1 comparison. Rejected: dropping the masked-cell alignment rule for every matrix, which would also accept non-unit weights on `NA` responses and weaken the existing non-unit guard.

## 4. Checks Run

```
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 NOT_CRAN=true
pkgload::load_all("."); TMB::openmp(1)
testthat::test_file() on the weights suite listed below
```

Weights suite: 96 tests, 358 expectations passed, 0 failed, 0 skipped.

Files:
- `test-issue-2133-all-ones-weights.R` (5 tests, 7 expectations)
- `test-weights-unified.R` (6 / 31)
- `test-wide-weights-matrix.R` (14 / 29)
- `test-cov-1125x-weights-shape-errors.R` (7 / 15)
- `test-include-na-weights-long.R` (4 / 24)  # #2051 / #2121
- `test-coverage-sz-1127.R` (17 / 37)
- `test-cov-1124d-helpers.R` (10 / 84)
- `test-gapclose-next-steps.R` (10 / 33)
- `test-weights-nse-data-column.R` (4 / 7)
- `test-weights-nse-traits-nested.R` (4 / 9)
- `test-lme4-style-weights.R` (11 / 73)
- `test-issue-1950-zero-weights.R` (2 / 6)
- `test-cbind-binomial-weights.R` (1 / 1)
- `test-select-lv-weights.R` (1 / 2)

Not run: full `devtools::test()`, `R CMD check`, pkgdown.

Stale-wording scan: `rg -n "value where" tests/testthat R/weights-shape.R` — remaining hits are the non-unit abort and unrelated NA-guard comments.

## 5. Tests of the Tests

The new issue test fails on `origin/main` (`weights` has a value where `Y` is NA) and passes after the change. Boundary: non-unit matrix still aborts; `NA` weight on an observed cell still aborts; aligned `NA` weights still accepted. `#2051` include-mode tests still pass.

## 6. Consistency Audit

`rg -n "all-ones|matrix\\(1" tests/testthat/test-wide-weights-matrix.R tests/testthat/test-gapclose-next-steps.R` — the remaining all-ones cases are the accepted scalar-equivalent path; the next-step abort is now pinned on a non-unit matrix.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

Inspected #2133, #2051, and merged PR #2121. No issue comments posted.

## 8. What Did Not Go Smoothly

The first weights-suite run failed one `#2051` traits() assertion because `tidyr` was missing in the environment; after installing it the same file passed.

## 9. Team Learning

Ada: unit-weight broadcasts and explicit unit-weight matrices have to share the masked-response rule, or wide users hit a false validation error.

## 10. Known Limitations And Next Actions

Non-unit matrices still require `NA` weights on masked response cells. That stricter alignment rule is unchanged.
