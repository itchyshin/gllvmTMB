# COM-Poisson blocked rank-selection tutorial

## 1. Goal

Add the R walkthrough and package data for the private paired comparison.

## 2. Implemented

The rank article uses three simulated count traits and two named kernels
on the same 64 groups. The example compares ranks zero and one per kernel
using four supplied clade folds. It shows how to inspect the candidate
table, messages, selected ranks, and refit. The saved four-row table
reports the blocked loss next to the code.

Mathematical contract. The tutorial uses the existing `COMPoisson()`
selector, with a log-rate predictor, one shared fitted dispersion
exponent, and trait-specific variances at either rank. The changes are
limited to the article and its data assets.

## 3a. Decisions and Rejected Alternatives

The example follows the repeated NB1 comparison. Both new chunks use
`eval = FALSE` for the default article render. The displayed scores
come from the frozen four-fold grid, and the exact visible chunks have
a separate replay.

## 4. Files Touched

- `vignettes/articles/model-selection-latent-rank.Rmd`
- `inst/extdata/structured-rank-compoisson-responses.csv`
- `inst/extdata/structured-rank-compoisson-kernel.csv`
- `docs/dev-log/check-log.d/2026-12-16-compoisson-rank-tutorial.md`
- `docs/dev-log/after-task/2026-12-16-compoisson-rank-tutorial.md`

## 5. Checks Run

The literal example replay scored all 16 folds and selected `(0,0)`
with a 1,144-count refit. The full article rendered successfully. Chrome
checks verified the new section on desktop and mobile.

See the [command and result log](../check-log.d/2026-12-16-compoisson-rank-tutorial.md).

## 6. Tests of the Tests

The fixture comparison checks bytes before fitting. The literal replay
asserts the four candidate rows and 16 finite held scores, compares the
reported losses with the saved run, and checks the held-group assignment
and refit size. The BIC call exercises the route's explicit refusal.

## 7a. Issue Ledger

Draft #2140 was identified during preflight. This documentation slice
is local on `codex/compoisson-rank-starts`. Tracker activity was read-only.

## 8. Consistency Audit

The R article's model and limitations match `man/COMPoisson.Rd`,
`R/compoisson-rank-structured.R`, and the held score in
`R/compoisson-rank-fit.R`. The nearby named-rank capability text in
`docs/design/35-validation-debt-register.md` is still partial. The article
keeps its existing pkgdown entry. Roadmap and design-document changes
are out of scope.

Naturalness assessment. Style 2/10, moderate confidence from a self-review
of the added worked example on 2026-12-16 against the neighboring count
examples. The opening clade question gives a prediction target before the
syntax, and the closing count totals identify exactly what went into the
refit. No prose repair was needed. Science passed against the private
selector and held-score implementation. Facts were checked against the
fixture and private grid. Literature references were inapplicable.

## 9. What Did Not Go Smoothly

The archived installation preceded the new assets. The check therefore
used a local copy of that installation with the two verified data files
added in `extdata`. The executable DLL matched its archived hash.
The report structure passed. The repo-wide acceptance scan flags
open iSDM response-information and temporal AR(1) work in other lanes.

## 10. Known Residuals

The coordinator owns the paired integration and review. The page and its
data are private. This check has no package-wide suite or post-selection
calibration results.

## 11. Team Learning

Memory receipt: Applied the scoped lease and exact-runtime evidence rules.
Golden Set: Both example CSVs are byte copies from the paired fixture.
For an optional expensive example, replaying literal source separately
allows the full article render to remain independent of the new fit time.

## 12. Cross-Product Coverage

Covers: the local R article and its two-kernel, three-trait COM-Poisson
clade-fold workflow on the supplied data.

Does NOT cover: other COM-Poisson model specifications, verified
information criteria, interval calibration, full package checks, or
the Julia tutorial.
