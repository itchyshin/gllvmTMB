# Blocked Gaussian rank selection for two named kernels

## 1. Goal

Score whole-unit held blocks for two fixed named Gaussian covariance kernels
through `select_lv()` and `gllvmTMB(rank_candidates = ...)`. The comparison uses
positive ranks, one response vector per group, trait intercepts and fixed
positive observation error.

## 2. Implemented

Each fold fits a model on the training rows. The score reconstructs observed
cells from the fitted group and trait indices and checks their identities and
values against the training data. It compares the native log likelihood
with the reconstructed normalized Gaussian density at those measured cells.
The audit records training and held cell and group counts, plus any failed
fold message. The selector requires every candidate fold to be scored before
choosing and refitting the winner.

The covariance between group-trait cells `(g, t)` and `(h, s)` is
`K_left[g,h] B_left[t,s] + K_right[g,h] B_right[t,s] +
sigma_eps^2 I[(g,t)=(h,s)]`. Each effective source kernel includes the
native diagonal adjustment of `1e-8`. Each `B` is the fitted named total
trait covariance and includes the trait-specific diagonal when requested.
The held score uses the conditional mean and Schur complement of the training
block at its fitted parameters. The native likelihood and formula grammar
are unchanged.

## 3a. Decisions and Rejected Alternatives

Both sources use the unit column, the default `rho = 1`, and positive ranks.
The implementation uses the observed joint covariance on the full group
labels to evaluate the held block. It uses the existing blocked-grid
eligibility policy.

The all-data-parameter leakage control fits every candidate on all rows, then
uses those parameters to score each nominal held block. This intentionally
uses held outcomes during parameter fitting and supplies a negative control.
The automatic `gllvmTMB()` rank-selection entry point runs the same
training-only workflow as `select_lv()`.

## 4. Files Touched

- `R/select-lv-structured.R`
- `R/select-lv.R`
- `man/select_lv.Rd`
- `tests/testthat/test-select-lv-named-kernel-cv.R`
- `docs/dev-log/after-task/2026-12-15-named-kernel-blocked-cv.md`

## 5. Checks Run

Native base `5befb3abcb52faa571d313411a2447aa43cb01e5`. The
isolated build used one thread and the base native sources. Loaded
DLL MD5 `ccafa0c229738c67984fefce84b66ef6` in all R runs. The paired
fixture kept the same 20 group labels, four folds, five traits, both
fixed inputs, observation SD 0.25 and R seed 3215. Each kernel had
`unique = TRUE`. The regular test fixture also uses seed 3215.

| Panel | Scored folds | Training-only winner from both public APIs | Maximum dense replay gap | All-data-parameter leakage control |
|---|---:|---|---:|---|
| 98 measured cells | 16/16 | (1,1) | 4.41e-13 | (2,2), +6.40 to +30.44 log units per fold |
| 100 complete cells | 16/16 | (1,1) | 4.98e-13 | (2,2), +5.54 to +26.91 log units per fold |

Both public APIs returned identical candidate tables and fold scores on each
panel and both selected fits returned. Measured-panel losses were 150.871,
163.279, 163.967 and 172.804 in rank order (1,1), (1,2), (2,1), (2,2).
Complete-panel losses were 149.783, 158.026, 159.492 and 163.759 in the
same order. The dense replay checked group and cell counts, native training
likelihoods, joint likelihoods, and held conditional scores at saved training
parameters.

`R CMD INSTALL` succeeded. The focused test passed 13 assertions and the
existing public structured rank test file passed 72. The help file was
regenerated with the roxygen Rd roclet, parsed by `tools::parse_Rd()`, and
spot-checked with `tools::Rd2txt()`. `git diff --check` passed.

The raw scripts, logs and fold CSVs are in
`~/local-scratch/lanes/g33b-two-named-kernels-r-20261215/`.
The fixture is in the coevolution repository under
`docs/dev-log/rank-selection/receipts/two-named-kernels/`.

## 6. Tests of the Tests

The focused test failed on the base at the old phylogenetic-plus-ordinary
structure guard. It now compares both public calls, repeats a native training
fit, and checks its density against an independent dense calculation. It
checks that the all-data-parameter control changes the score and that zero
ranks, a crossed group, additional predictors and repeated units are rejected.

## 7a. Issue Ledger

Local work for the named-kernel part of the structured rank preview. The
existing preview PR is #2140. No issue or PR action was taken.

## 8. Consistency Audit

`rg -n 'Gaussian blocked|named.kernel|rank_candidates' README.md ROADMAP.md NEWS.md docs/design/35-validation-debt-register.md docs/dev-log/known-limitations.md vignettes/articles/model-selection-latent-rank.Rmd`
found existing scope notes and the earlier phylogenetic example.
The help text now describes both Gaussian layouts. The existing
reference example, the README and the article example use the prior supported
layouts. Roadmap and pkgdown navigation changes are N/A for this local slice.
The native positive-error fit is KER-03A. The structured rank register and
tutorial updates belong to the integration slice.

## 9. What Did Not Go Smoothly

The first independent R replay used the trait dimension for the group count
after transposing the response matrix. The public measured grid and entry-point
comparison had finished successfully. The corrected replay reran both panels.
The failed scratch log remains beside the successful outputs.

## 10. Known Residuals

Full package checks and three-platform CI remain open. The paired runs cover
two masks on one response draw. Structured rank recovery, predictive
calibration and post-selection inference remain unverified. The report
structure check passed. The repository-wide closeout compiler reported
unmet ledgers inherited from the base under `.unlazy/ijsdm-response-information-forensics/`,
`.unlazy/ijsdm-response-information-GATES.md`, and `.unlazy/temporal-ar1/`.

## 11. Team Learning

The named covariance extraction and an independent dense score catch
different errors. Comparing the reconstructed training density to the native
likelihood checks normalization and kernel alignment. The leakage control
shows that an apparently held score can favor higher ranks when held outcomes
influence the parameters.

Memory receipt: the repo LOAD-FIRST manifest, lane preflight and ownership
lease, compute estimate, source-bound fit provenance, and the after-task audit
guided the work.

Golden Set: consulted the case list for completion overclaim. The report
separates this tested local slice from package-wide and release checks.

## 12. Cross-Product Coverage

Covers native TMB Gaussian identity rank scoring on a complete and a measured
wide response matrix, two named sources, fixed positive observation SD, and
both public rank-selection entry points. The check does NOT cover crossed or
replicated groups, rank zero, estimated source strength, zero observation
error, other response families, or Julia parity.
