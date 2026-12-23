# Fixed-matrix Gaussian animal rank selection in R

## 1. Goal

Compare ordinary and animal covariance ranks using a supplied relationship
matrix, complete wide Gaussian responses and measured-cell BIC.

## 2. Implemented

The R formula shortcut and named selector now accept the two-source model with
trait intercepts, one complete row per unit, known positive observation SD and
a fixed positive-definite `A`. The selector aligns `A` to the fitted labels and
evaluates it once. A covariance term with `unique = TRUE` keeps its own
trait-specific variance at rank zero. A held term can use that same diagonal
model without adding a search column.

With traits stacked within units, the covariance is
`A ⊗ Σ_animal + I ⊗ Σ_tip + σ²_obs I`. Each source covariance has the
shared factor term `ΛΛᵀ` and, when requested, the diagonal `Ψ`. Rank
zero removes `ΛΛᵀ` from that source. The fitted models and BIC use the
existing unweighted native likelihood.

## 3a. Decisions and Rejected Alternatives

Use the same formula rewrite for a held rank and a grid rank. Rewritten
terms carry the aligned matrix. Compare its Frobenius-normalized form to
`I/sqrt(n)` at the agreed inclusive `1e-10` cutoff, with max-absolute
prescaling to stabilize normalization. The shared generic SVD predicate
still applies to established non-animal selector paths. Assumptions
without guidance: none.

## 4. Files Touched

- `R/select-lv-structured.R`
- `tests/testthat/test-select-lv-animal-fixed-a.R`
- `inst/extdata/animal-fixed-a-A-ordered.csv`
- `inst/extdata/animal-fixed-a-Y-sites.csv`
- `inst/extdata/animal-fixed-a-labels.txt`
- `vignettes/articles/model-selection-latent-rank.Rmd`
- `docs/dev-log/after-task/2026-12-20-paired-formula-animal-rank-r.md`

## 5. Checks Run

- R 4.6.0, single-threaded BLAS and package code loaded with
  `pkgload::load_all(compile = FALSE)`. Source base
  `0cf23a6b292bce69dc1e1a16b83b0cca2e4e6184`, seed `8135f949b`.
  The reused DLL comes from the seed worktree and has SHA-256
  `5653e59f3b1041208bda344f69ebdf62d6c82432f056311d9ea611218de83c8a`.
  Native sources are byte-identical between the base and seed.
- `testthat::test_file("tests/testthat/test-select-lv-animal-fixed-a.R")`
  passed 43 assertions with zero failures and warnings. The four rank
  pairs used 144 observations and 12, 16, 16 and 20 parameters.
  The BIC winner was `(animal = 0, tip = 0)`.
- The first four cases of `test-select-lv-structured.R` (lines 1–105)
  passed 50 assertions through a temporary extracted test file, with
  zero failures and warnings. A separate probe confirmed the generic
  SVD predicate admits the `n = 36`, `delta = 1e-11` matrix.
- `cmp` confirmed that all three R package fixtures are byte-identical
  to the corresponding Julia tutorial assets.
- `pkgdown::check_pkgdown()` reported no problems.
- `pkgdown::build_article("articles/model-selection-latent-rank", lazy = FALSE, new_process = FALSE)`
  rendered the full rank article to a temporary local site. The output
  section showed the installed fixture path, the held-rank guidance,
  and four `ok` candidates with BIC 469.7995, 473.8592, 477.9748
  and 486.2411 in `(0,0), (0,1), (1,0), (1,1)` order. The render
  emitted Pandoc flag deprecation warnings. The HTML SHA-256 is
  `ea7c001411d51abb7a8ee887963fac6086419e23ab2bd59709f043f476bcea5d`.
- R syntax checks and `git diff --check` passed.

## 6. Tests of the Tests

The 36-unit, `delta = 1e-11` fixture reaches the stricter animal boundary
even though the shared SVD rule admits it. The `1e-10` compound-symmetry
control reaches candidate validation, so rejecting every near-identity
matrix would fail the test. Offsetting the row and column permutations
would expose positional handling. The numeric `animal_indep() + indep()`
fit checks that rank zero keeps both sources' trait variances. The two
held-rank columns compare their statistics with the corresponding
slice of the two-auto search.

## 7a. Issue Ledger

No GitHub issue was changed in this child lane. R help, validation
inventory and the shared check log remain parent integration decisions.
Roadmap status update: N/A.

## 8. Consistency Audit

The existing wide `gllvmTMB()` branch and `select_lv()` named-list
branch both route through `.lv_select_structured()`. The LHS and
numeric model syntax use existing fit entry points. The named covariance
rank subsection of the validation register describes the neighbouring
structured-rank evidence. This receipt makes no register status change.
Searches used `animal.*rank|fixed-A|fixed animal|positive integer|\bS_B\b|\bS_W\b|\\bf S`
and `animal_latent|animal_indep` across the selector, reference, article,
status and navigation files. The older NEWS entry at line 797 refers to
the original one-source selector. The changed example uses the existing
registered article.

Tutorial self-review, version `fixed-animal-v1`, 2026-12-20: 2/10
perceived AI-like style, moderate confidence for a short section reviewed
by its editor. The installed `extdata` route locates the fixture, and
the text explains why only the searched term has a rank column. The
science gate matched the selector and fixture tests. The factual gate
checked filenames, controls and declared limits. References do not apply.
The exact-draft assessment check returned `ASSESSMENT_RECORDED` for SHA-256
`911229f0afff37857017aab3c069c818283e5fc28967de0280c0c37dff5634c2`.
The editor saw the example and used no calibration controls.

## 9. What Did Not Go Smoothly

The first targeted render used the base article name. The retry used the
directory-qualified `articles/model-selection-latent-rank` name.
The after-task structure passed its focused validator. The aggregate
closeout compiler stopped on pre-existing iJSDM and AR1 acceptance
ledgers outside this lane.

## 10. Known Residuals

Full R package checks, hosted CI, cross-package score comparison and
publication remain integration gates. The upper near-identity control
exercises selector admission before fitting.

CARRIED-OVER: `codex/paired-formula-animal-parity` is a local branch for
parent integration. Resume with
`git show --stat codex/paired-formula-animal-parity` in this worktree.
FINDINGS-OF-RECORD: none beyond the slice recorded here.

## 11. Team Learning

Memory receipt: the repository's LOAD-FIRST manifest, branch ownership
map, Bolker validation briefing and targeted cross-repo guards shaped the
pinned-source test and its numeric diagonal comparator.

Golden Set: no changed hub or release guard in this slice. The intended
boundary was checked directly in the selector and generic SVD predicate.

## 12. Cross-Product Coverage

Covers complete fixed-`A` Gaussian animal plus ordinary BIC, named and
automatic rank paths, trait covariance extraction for the fixture winner,
and the reader's wide formula. The evidence does NOT cover mixed
families, missing responses, blocked CV, relatedness estimated from the
responses, rank recovery or post-selection interval calibration.
