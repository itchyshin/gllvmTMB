# After Task: AGHQ convergence uses the true outer gradient (#1776)

**Branch**: `cursor/issue-1776-aghq-true-gradient-1225`
**Date**: `2026-12-25`
**Roles (engaged)**: Gauss / Fisher / Curie / Rose

## 1. Goal

Stop the ordinary AGHQ adaptation loop from reporting `converged = TRUE` when only the inner frozen-adaptation gradient meets `aghq_grad_tol` / `aghq_grad_tol_rel`. A convergence claim now also requires the true AGHQ gradient, measured by central differences of the re-adapted objective, to meet those same tolerances.

## 2. Implemented

- At the ordinary candidate stop, the engine now evaluates the true AGHQ gradient of F (nodes re-adapted at the current parameters).
- If that gradient misses the unchanged tolerances, the existing first-order-corrected recovery from #1746 is tried.
- `fit$aghq$converged` is TRUE only when the true gradient meets the tolerances. `fit$aghq$grad_max` at that stop is the true gradient.
- Public control defaults are unchanged: `aghq_grad_tol = 1e-4`, `aghq_grad_tol_rel = 1e-6`.

## 3. Files Changed

- `R/fit-multi.R`
- `R/gllvmTMB.R`
- `man/gllvmTMBcontrol.Rd`
- `tests/testthat/test-aghq-true-gradient-1776.R`
- `docs/dev-log/after-task/2026-12-25-aghq-true-gradient-1776.md`

`NEWS.md`, `.github/`, `docs/dev-log/check-log.md`, and `AGENTS.md` were left untouched, as requested.

## 3a. Decisions and Rejected Alternatives

Decision: certify on the true gradient, and attempt the existing recovery before refusing convergence.
Rationale: the issue is a false convergence claim; recovery can still reach a true stationary point without loosening tolerances.
Rejected alternative: keep certifying on the inner gradient and only flag the true-gradient miss. That would leave `converged = TRUE` on the reproduced cell.
Confidence: high for the ordinary template loop. Nested AGHQ is a separate engine and was not changed.

## 4. Checks Run

Reproduction on `origin/main` (`77fe55fa5`), q = 1 binomial cell (`seed = 11`, `n = 80`, `p = 4`, `aghq = 9`, `aghq_ridge = Inf`, `aghq_multistart = FALSE`):

- `converged = TRUE`
- stop: `converged (adaptation mode fixed; gradient below tolerance; max |grad| = 0.000112, relative 5.35e-07)`
- inner max |grad| = 0.000112173
- true max |grad| = 0.000260381 (relative 1.24223e-06)

After the fix, the same cell:

- `converged = TRUE`
- stop: `converged (adaptation mode fixed; true AGHQ gradient below tolerance; max |grad| = 9.8e-05, relative 4.68e-07)`
- true max |grad| = 9.802221e-05

Commands:

```
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 NOT_CRAN=true
# TMB::openmp(1) after loading gllvmTMB
testthat::test_file("tests/testthat/test-aghq-true-gradient-1776.R")
# on main: FAIL 1 / PASS 9
# after fix: FAIL 0 / PASS 10

testthat::test_dir("tests/testthat", filter = "^aghq")
# files: 23; tests: 184; passed: 2602; failed: 0; skipped: 0; error: 0

testthat::test_file("tests/testthat/test-fix-2049-aghq-retape.R")
# passed: 18; failed: 0
```

## 5. Tests of the Tests

The new file fails on unfixed `main` with:

`converged=TRUE but true max |grad| = 0.000260381 (rel 1.24223e-06); inner = 0.000112173`

## 6. Consistency Audit

- `rg -n "true AGHQ gradient" R/fit-multi.R R/gllvmTMB.R man/gllvmTMBcontrol.Rd`
- `rg -n "frozen-node|quadrature points held fixed" R/gllvmTMB.R man/gllvmTMBcontrol.Rd`

Help text now states that a convergence claim uses the full AGHQ gradient.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

Inspected itchyshin/gllvmTMB#1776. No issue comment was posted.

## 8. What Did Not Go Smoothly

The original seed-2003 runaway cell no longer shows the false ordinary-loop certificate on current `main`; recovery or the rank-two direct solver now handles that cell. The q = 1 cell above still reproduced the inner-versus-true gap.

## 9. Team Learning

Gauss: the live AGHQ tape still holds nodes as data, so the true gradient remains a central difference of the re-adapted objective.
Fisher: the existing 1e-4 / 1e-6 pair was kept; the relative leg is what the inner gradient used to sneak under.
Curie: the regression test recomputes the true gradient independently of `fit$aghq$grad_max`.
Rose: help text previously documented the inner-gradient rule as intended behaviour.

## 10. Known Limitations And Next Actions

The reporting tape still holds nodes fixed, so post-fit `obj$gr()` can differ from `fit$aghq$grad_max`. Nested AGHQ certification was not changed in this slice.
