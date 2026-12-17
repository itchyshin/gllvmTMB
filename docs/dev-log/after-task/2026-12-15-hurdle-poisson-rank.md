# Hurdle Poisson rank selection in R

## 1. Goal

Select the phylogenetic and ordinary source ranks for a replicated hurdle Poisson model with one occurrence intercept per trait.

## 2. Implemented

The named `select_lv()` grid and the `gllvmTMB()` rank shortcut accept `hurdle_poisson()`. The selected fit exposes the native zero-truncated count fit, per-trait Bernoulli rates and log likelihoods, original observation masks, and standard `logLik()`, `nobs()`, `family()` and print methods.

Measured zeros enter the Bernoulli likelihood and the measured basis for cell BIC. Groups with measured zeros count towards group BIC. Only positive observations enter the native count likelihood. Held scores add the training-rate Bernoulli mass to the joint-minus-training positive-count log likelihood. The fold table retains measured cells, measured groups, positive counts, zeros, missing cells and any failed attempts.

## 3a. Decisions and Rejected Alternatives

The specified model factorizes because the Bernoulli intercepts are separate from the structured count predictor. The R selector reuses the positive-count likelihood and its existing fold integrator. A native hurdle distribution in TMB would duplicate work for this model. The dedicated result class exposes each component without attaching the usual single-model prediction and inference methods to the combined fit.

Assumptions made without asking: none. The parent coordinator approved the rank-only constructor, component access and prediction scope before production edits.

## 4. Files Touched

- `R/hurdle-poisson-rank.R` contains the constructor, occurrence likelihood and result methods.
- `R/select-lv-structured.R` joins the two components on the original measured basis and preserves the fold audit.
- `R/gllvmTMB.R` guards rank-only use and describes the shortcut. `R/select-lv.R` links structured uses to the family help.
- `NAMESPACE`, `man/hurdle_poisson.Rd`, `man/gllvmTMB.Rd` and `man/select_lv.Rd` deliver the exported API and generated help.
- `tests/testthat/test-select-lv-hurdle-poisson.R` exercises the public workflows and failure controls.
- This report records the local handoff. Drivers, logs and tables are kept in the worktree's ignored `.unlazy/g29-r-hurdle/` directory.

## 5. Checks Run

The base is `a00f1ef74403581fa7c43dff23609f05e4c352b9`. Both archive directories contain `source-pins.txt` with the R source, driver, fixture and native DLL SHA-256 digests. The known native DLL came from a build of the same `src/` tree, compared against the donor and checked byte-for-byte for the compiled source files and headers. The source has no C++ changes.

- The initial one-thread regression check exited 1 because `hurdle_poisson()` was absent. The expanded hurdle suite passed 56 assertions with zero failures, errors or warnings. The six adjacent truncated-Poisson tests passed 98 assertions with zero failures, errors or warnings.
- On the archive grid that included both rank-zero sources, all four BIC candidates and 16 CV fold scores qualified. BIC and blocked CV chose `(0,0)` at 1307.72509274744 and 616.493202988144, respectively. The archive contains 392 measured cells, 219 positive and eight missing. That grid and the dataset audit ran on one thread in about two minutes.
- On the principal grid with phylogenetic ranks zero and one and ordinary ranks one and two, all four BIC candidates and 16 CV fold scores qualified. BIC chose `(0,1)` at 1332.62085750286. Blocked CV chose `(0,2)` at 619.180873721150. Both choices match the pinned R count-component baseline.
- The principal explicit and shortcut runs returned identical candidate tables, fold tables, selected ranks, occurrence estimates, native optimizer parameters and hurdle log likelihood. The combined one-thread archive took 303.65 seconds. The archived held perturbation probe took 27.23 seconds.
- The generated Rd help was processed with the repository's roxygen settings. `git diff --check` passed.

## 6. Tests of the Tests

A simulated fixture chooses ordinary rank zero with cell BIC on 573 measured outcomes. Applying the positive-only BIC penalty to the same likelihood and parameter counts selects ordinary rank one. This guards which sample size the selector uses to choose the winner.

The blocked test changes a held zero to a positive count and then changes that positive count. Each change affects the held score and leaves the training occurrence estimates, count inputs, count parameters and hurdle likelihood identical. An all-zero holdout contributes its Bernoulli mass. An unsupported required training fold retains its audit row and withholds the winner.

On the archived principal fixture at `(0,1)` and fold one, changing a held positive count by two moved the score by −0.213399614930609 and changing a held zero to two moved it by −1.02989298518469. Both training reruns reproduced the archived endpoint exactly. The two changes preserved the native parameters, objective, count inputs, occurrence estimates and the combined training log likelihood of −430.048443427220.

## 7a. Issue Ledger

G29 implementation covers the separately parameterized Bernoulli hurdle with a masked, zero-truncated Poisson count component. The count fit checks both source diagonals and the group mapping as well as the native positive-cell mask and likelihood support.

## 8. Consistency Audit

Checked that the structured selector uses the original measure for IC comparisons, while the count fitter and held-count integrator use the positive subset. Explicit selection and the shortcut preserve the same candidate records and selected components in the focused workflow. The new fit is a separate S3 result, leaving the legacy positive-count object and its methods exposed through `count_fit`.

The parent coordinator independently replayed all 16 R training points and held scores with a maximum absolute difference of `3.10e-10`.

## 9. What Did Not Go Smoothly

The native worktree tool remained pending. The checkout was created at the requested path using Git after verifying the path was absent. The first R file lease overlapped the closed G27 lane, and production edits waited for that owner to release it. The first roxygen call without repository configuration produced unrelated formatting changes. Regeneration with the repository defaults removed that drift. The adjacent test runner needed test-time access to internal functions. The rerun with the normal development namespace passed.

## 10. Known Residuals

The assignment is a local package change. Full all-platform package checks, release, tutorial changes and public site integration are outside the lane. The parent coordinator owns independent paired replay and cross-runtime interpretation. The report structure passed validation. The repository-wide validator also found three open inherited ledgers for response information and temporal AR1.

## 11. Team Learning

Memory receipt: the exact-source and lease guards shaped the isolated checkout, the hard boundary before production edits and the handoff source pins. The fixed likelihood alignment and archived count component guided the typed result.

Golden Set: targeted native truncated-Poisson rank checks and the focused hurdle cases cover existing count inputs, support failures, rank reversal, held-only perturbations and shortcut equivalence.

## 12. Cross-Product Coverage

This covers unweighted native Laplace rank selection with replicated phylogenetic and ordinary sources, fixed logit occurrence intercepts, separate positive-count covariances, missing responses, measured cell and group criteria, and blocked whole-group scoring. It does NOT cover direct non-rank hurdle fitting, mixed hurdle families, latent or covariate occurrence models, general hurdle prediction, inference or calibration.
