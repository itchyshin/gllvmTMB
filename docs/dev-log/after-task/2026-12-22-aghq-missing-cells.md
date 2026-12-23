# After Task: missing trait cells for two-factor Poisson AGHQ

**Branch**: `claude/aghq-missing-cells-1222`
**Date**: `2026-12-22`

## 1. Goal

Let `gllvmTMBcontrol(aghq = 9)` fit Poisson counts with two factors when some traits were not
recorded at some sites, refuse data that cannot support the model, and test it by rules fixed
before the results.

**Outcome:** built, and all five study rules are met. Not merged.

## 2. Implemented

- The likelihood uses only recorded cells. An unrecorded cell integrates to one and drops out.
- The fit is refused, naming the traits, when too few pairs of traits were recorded together
  to estimate two factors.
- The fit warns when more than one answer may fit equally well, or when the factors rest on
  few pairs or on pairs with fewer than 10 shared sites.
- Every fit with gaps says how many cells are missing and that they are not treated as zeros. It
  also names how many sites have no record at all.
- A 900-fit study: `dev/aghq-general/missing/RESULTS.md`.
- A design for standard errors: `dev/aghq-general/standard-errors/DESIGN.md`. Nothing built.

## 3a. Decisions and Rejected Alternatives

- Only Poisson with two factors, because that is what was agreed and tested.
- Rejected: relaxing the admission check alone. It gave wrong likelihoods with no warning.
- Rejected: refusing below 10 shared sites. It is a caution, because the number is a choice.
- Assumption: an AGHQ request with gaps outside this case keeps the Laplace fit, as before.

## 4. Files Touched

`R/aghq-nested.R`, `R/fit-multi.R` (AGHQ block), `R/gllvmTMB.R` and `man/gllvmTMBcontrol.Rd`
(help text), `tests/testthat/test-aghq-nested-missing.R` (new), `helper-aghq-nested.R`,
`test-aghq-nested.R`, `test-aghq-laplace-agreement.R`, `dev/aghq-general/missing/`,
`dev/aghq-general/standard-errors/`, the handover and this report.

## 5. Checks Run

- Full suite on Totoro, on the code joined with `main` at `8b64585d5`: 954 files, 38,906 checks
  passed. Two files failed there because the copy has no git history or Julia checkout. Both
  pass in the worktree (206 checks).
- `R CMD check --as-cran` without tests, vignettes or manual, on the same code: 0 errors, 1
  warning, 4 notes. The warning (non-ASCII text in `R/select-lv-structured.R`) and the note on
  `tail` come from files this branch does not touch.
- Study: scored twice with separate scripts, then by an independent reviewer from the plan
  alone. Same numbers each time.
- Four independent reviews at the end (study, code, standard-error design, the two fixes), each
  checked by a second reviewer. They found no numerical error. Confirmed points were corrected:
  three messages, one missing test against Laplace, the wording of the results, and a cost
  estimate for the standard-error study that was about half the real one.

## 6. Tests of the Tests

Six bugs were planted, among them checking duplicates over unrecorded rows and dropping the
warning. The tests caught all six. An earlier reviewer had planted 26 and 18 were caught; the
gaps that mattered are the ones now covered.

## 7a. Issue Ledger

- Fixed as drafts: itchyshin/gllvmTMB#2169 and itchyshin/gllvmTMB#2170.
- Seen, not changed: the alternative AGHQ start for binomial fits averages placeholder zeros
  (`R/fit-multi.R`, start only). `anova()` may treat fits that differ only in which zero cells
  are missing as the same data. Both from reading, not reproduced.

## 8. Consistency Audit

The full suite found one older test that expected gaps to be refused
(`test-aghq-laplace-agreement.R`). It was updated; no other file has that expectation.

## 9. What Did Not Go Smoothly

- A sub-agent overwrote the shared test runner, so one rerun tested another branch and passed.
  The Totoro failure exposed it. The runner is now private and prints the tree it tested.
- The study took 2 h 15 min against an estimate of 1.5 h. The busy machine slowed the fits.

## 10. Known Residuals

- AGHQ was only slightly closer to the truth than Laplace in this study, and much slower.
- No standard errors or intervals. AGHQ-POIS-01 stays partial; `confint()` is unchanged.
- When recording depends on the count itself, estimates are biased and the fit gives no sign.
- Sub-agents did the reviews. No person has read the code yet.

## 11. Team Learning

Print the source tree in every test log. A pass from the wrong tree looks the same as a pass.

## 12. Cross-Product Coverage

Covers: Poisson log link, two factors, one row per recorded cell, five or more traits, both
dropped rows and `miss_control(response = "include")`.

This does NOT cover: one or three factors with gaps, binomial or any other family with gaps,
weights, repeated rows, structured terms, loading ridge, REML, standard errors, `aghq =
"auto"`, or the Julia package.
