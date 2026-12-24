# Optional delta Gamma restart for the rank selector (R)

**Branch**: `claude/delta-restart-1222`
**Date**: `2026-12-22`
**Roles (engaged)**: `Ada, Rose`

## 1. Goal

Give `select_lv()` an optional restart for masked delta Gamma blocked-CV rank
comparisons, matching the Julia selector, so both packages report the same
answer on the two recorded omission patterns or state the difference.

## 2. Implemented

`delta_restarts = FALSE` in `select_lv()` and `gllvmTMB()`. When `TRUE`, the
rank-one phylogenetic, rank-zero ordinary candidate in each training fold
competes the default fit against two fits started from the rank (0, 0) and
rank (0, 1) training fits (start loadings scaled by 0.7 and 1). A retry wins
only if it is eligible and raises the training log likelihood by more than
1e-8. The full-data refit is not restarted. Every attempt is recorded in
`restart_attempts`. Bad values, non-delta-Gamma families, other criteria,
unmasked data, a second restart option, and unsupported term layouts are
refused. Help text, the rank-selection article and NEWS describe it.

## 3. Files Changed

- `R/select-lv-structured.R`, `R/select-lv.R`, `R/gllvmTMB.R`
- `man/select_lv.Rd`, `man/gllvmTMB.Rd`
- `tests/testthat/test-select-lv-delta-restarts.R` (new)
- `vignettes/articles/model-selection-latent-rank.Rmd`, `NEWS.md`
- this report

## 3a. Decisions and Rejected Alternatives

Decision: a new argument `delta_restarts`. Pros: follows `gaussian_restarts`
and `nb1_restarts`; `count_restarts` is documented for count families and
delta Gamma is not a count. Cons: one more argument. Rejected: extending
`count_restarts`. The name is the maintainer's call; the internal mapping is
one line (`delta_restart <- delta_restarts` in `.lv_select_structured`), and
the public token appears in the two signatures, their docs, the forwarding list
in `gllvmTMB()`, the tests and the article, so a rename is a global replace.
Confidence: medium on the name, high on the behaviour.

Decision: restart budget 250 iterations and 1000 evaluations per attempt,
matching what the count restarts use at this size. Not tuned.

## 4. Checks Run

All on Totoro, R 4.6 with a private library, one thread. Source shipped with
tar; the tests loaded the installed lane library.

- New file `test-select-lv-delta-restarts.R`: 59 pass, 0 fail (6 tests).
  Before the change (base library) all new tests errored.
- `test-select-lv-delta.R` 54, `test-select-lv-count-restarts.R` 26,
  `test-select-lv-automatic-structured.R` 21, `test-select-lv-structured.R`
  965 (2 skips): all pass, same counts on the base build.
- Paired run, both omission patterns, restart on: R and Julia (1.10.14 and
  1.13.5) both select (0,0); largest fold-score gap 0.0469 (original,
  candidate (1,0), fold 3) and 0.0002 (alternate). Tolerance 0.1.
- Restart off: candidate and fold files byte-identical to the base build.
  The 'off leaves the selector unchanged' test now also pins the base-build
  default scores for the rank (1, 0) candidate on the first pattern (blocked
  CV 550.6469071222, fold 4 log score -134.728182674384; from the selector run
  of commit 666a2db30), so a changed default path fails it.
- Controls that must be caught (known default disagreement, a 0.5 shift in one
  fold, swapped candidate scores): all caught. Verdict PASS.
- Evidence: `docs/dev-log/rank-selection/receipts/parity-finish/P6/` in the
  evidence checkout, with scripts, outputs and `verdict.txt`.

## 5. Tests of the Tests

The implementation was drafted before the tests were pinned. The tests were
then run against the base build and failed (4 of 4 errored), and pass now. The
decisive-fold test needs a log likelihood gain above 1 in fold 4, which the
default fit cannot reach, so it fails if the retry is a no-op.

Review fix run: a broken copy in which the default (1, 0) fit uses a loose
convergence tolerance fails the pinned-score test (54 pass, 2 fail, 1 error;
the fit stops converging, so the score is NA rather than shifted).

## 6. Consistency Audit

`rg -n "delta_restarts" R man tests vignettes NEWS.md`: signatures, docs, the
forwarding list and tests agree. No internal codes or em dashes were added to
shipped text.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

No issue opened or changed.

## 8. What Did Not Go Smoothly

The first retry fits were ineligible because rebuilding the control dropped the
selector's diagonal-retention flag; the control is now merged with
`modifyList`. A validation ordering error fired the NB1 message first; the
check order in `select_lv()` was changed.

## 9. Team Learning

Ada: the default R choice of (1,0) on the first pattern rests on a worse
training optimum in one fold (training log likelihood -403.91 against -402.81,
default gap 1.4146 in held score). Rose: the restart reaches the higher
training likelihood and the held score there is worse, so both packages move to
(0,0). The restart changes the selection on both patterns for R and on the
second for Julia; it should be read as a fix to the fit, not a better rank.

## 10. Known Limitations And Next Actions

Only delta Gamma, only rank (1,0), only masked data with trait-specific
diagonals and ranks zero or one. Delta lognormal is not covered. Fold 3 on the
first pattern is a near-flat fit where the two packages keep different starts
(gap 0.047; training log likelihood -405.61402 for the R fit kept, -405.61384
for the Julia fit kept). On the second pattern the default agreement on (1,0)
came from fits that both stopped early in fold 4 (-400.08 against -398.81 after
the restart), and only the (1,0) candidate is restarted. The name `delta_restarts` awaits the maintainer.
