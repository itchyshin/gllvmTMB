# After Task: names with braces in messages

**Branch**: `claude/rr-gt-braces-20261225` (built on `claude/gaps-r-20261225`)
**Date**: `2026-12-25`
**Roles (engaged)**: `Pat / Rose`

## 1. Goal

cli reads `{` and `}` in a message as code. A trait called `a{b}` stopped
`gllvmTMB()` on a binary response, and `extract_Sigma()` with a link residual,
with "object 'b' not found". Repair every message that pastes user text into a
cli template, in one way.

## 2. Implemented

- New internal helper `.gllvmTMB_cli_escape()` in `R/utils.R`. Pasted user text
  goes through it. User text inside cli markup is passed as a value instead,
  because an unpaired brace breaks markup even when it is doubled.
- Repaired: the skipped-Psi message, the `extract_Sigma()` notes, the
  mixed-family error of `check_auto_residual()`, the "do not cover all levels"
  error for trees and matrices, the non-finite design column error, the
  slope-only hint, the `gllvmTMB_diagnose()` next steps, the failed-rank lists
  of `select_lv()`, the one-level-factor warning of `screen_gllvmTMB()`, and all
  19 places that quote the text of an R error.
- The five local copies of the same escape now use the helper.
- Two neighbours: the offset error printed the trait name with doubled braces,
  and `phylo_coef()` with a tree that misses a trait stopped with
  "object 'helper' not found". Both now print the right text.

## 3. Files Changed

- `R/utils.R` (helper) and `R/{brms-sugar,check-auto-residual,column-coef-foundation,diagnose,extract-sigma,families,fit-multi,gllvmTMB,isdm-sources,lv-predictor,methods-gllvmTMB,missing-predictor,offset,screen-gllvmTMB,select-lv-structured,select-lv,traits-keyword,va-routing}.R`
- `tests/testthat/test-cli-user-text-braces.R` (new)
- `NEWS.md`, the check-log file and this report

## 3a. Decisions and Rejected Alternatives

Renaming or refusing such trait names was rejected: the model does not care
about the name, only the messages did. No help page changes, because no
argument or return value changes.

## 4. Checks Run

See `docs/dev-log/check-log.d/2026-12-25-cli-user-text-braces.md`.

## 5. Tests of the Tests

All 11 tests in the new file fail on the code before the change.

## 6. Consistency Audit

A parse of every file in `R/` listed each argument of a `cli_*()` call that is
not a fixed string (100 calls, and 13 more through wrappers), and each was read.
Those left alone hold package text, numbers, or values that cli prints without
running.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

No issue exists yet; the text for one is with the maintainer. Nothing was posted.

## 8. What Did Not Go Smoothly

The first non-finite test used `trait:x`; `Inf * 0` gives `NaN`, so another
check stopped the fit first. It now uses a plain predictor.

## 9. Team Learning (per AGENTS.md Standing Review Roles)

No separate reviewer was engaged.

## 10. Known Limitations And Next Actions

Nothing stops a later message from pasting a raw name again; the helper's
comment states the rule.
