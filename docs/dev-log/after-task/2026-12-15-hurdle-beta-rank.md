# Hurdle Beta rank selection in R

## 1. Goal

Select the phylogenetic and ordinary covariance ranks for the replicated two-source hurdle Beta model using the existing logit-logit `delta_beta()` specification.

## 2. Implemented

Both named `select_lv()` and the `gllvmTMB()` rank shortcut accept the logit-logit descriptor. The fit exposes the native Beta model, occurrence estimates, measured and positive masks, and standard `logLik()`, `nobs()`, `family()` and print methods. The positive component estimates a precision per trait. It uses the existing Beta fold scorer and its signed observed curvature.

The occurrence fit uses all measured zeros and positive proportions. It estimates each training rate from the corresponding groups. Cell BIC counts all measured outcomes, and group BIC counts groups with a measured outcome. The positive likelihood uses only supported interior proportions. The fold audit retains measured, positive, zero and missing counts and every required failure. The hurdle scorer can return a positive held log density.

## 3a. Decisions and Rejected Alternatives

The occurrence predictor has no latent field, so its likelihood factorizes from the Beta model. The existing masked Beta fit and blocked scorer supply the positive likelihood. The new `gllvmTMB_hurdle_beta` fit uses `positive_fit` and `positive_observed`. The count hurdle objects retain their `count_fit` and `count_observed` fields. The ordinary multivariate delta-Beta call still uses its existing refusal. Alternate links and exact ones receive explicit structured-admission errors.

Assumptions made without asking: none. The lane brief specified the existing family descriptor, the paired fixture and the output boundary.

## 4. Files Touched

- `R/hurdle-poisson-rank.R` shares the occurrence calculation, positive likelihood scoring and result methods across the three hurdle families.
- `R/select-lv-structured.R` admits the Beta descriptor on the named rank route and preserves both the original measured mask and the native positive mask.
- `R/gllvmTMB.R`, `R/select-lv.R`, `NAMESPACE`, `man/gllvmTMB.Rd` and `man/select_lv.Rd` register and describe the R result.
- `tests/testthat/test-select-lv-hurdle-beta.R` exercises the public fit, measured likelihood, positive held score, zero-only fold, and refusal and failure cases.
- This report records the local handoff. Runnable drivers, logs and fitted points are in the worktree's ignored `.unlazy/g31-r-hurdle-beta/` folder.

## 5. Checks Run

The exact base is `57bf688ca9e631397c334debf6b874a20542cc02`. The native library came from that checkout after the compiled source, headers and Makevars matched byte for byte. The initial one-thread RED exited 1 after 3.85 seconds at the unsupported structured-family boundary.

The focused run passed 231 assertions in 81.68 seconds with zero failures, errors or warnings. This includes 35 hurdle Beta, 56 hurdle Poisson, 27 hurdle NB2 and 113 family-constructor assertions. The adjacent native Beta and shared-predictor delta checks passed a further 132 assertions in 89.53 seconds. Roxygen regenerated both affected help topics and the generated S3 method registrations matched the checked-in entries.

The principal matched-zero fixture retained 784 measured outcomes, including 392 positive proportions, and 40 measured groups. All four full-data candidates qualified with 30, 34, 35 and 39 free parameters. Cell and group BIC selected `(0,2)` at 788.655900713559 and 687.487895461519, respectively. All 16 held scores qualified and blocked CV selected `(0,2)` at 312.181402627756. Every fold used 588/196 measured cells and 294/98 positive proportions.

The maximum differences from the archived R component runs were `1.03e-12` for fitted likelihood, `3.07e-12` for cell BIC, `9.95e-13` for a held score and `4.84e-13` for the positive Beta training or joint density.

The combined one-thread principal run took 456.55 seconds and exited zero without warnings. The explicit and automatic paths returned identical candidate and fold tables, selected ranks, masks, occurrence estimates, Beta precisions, native optimizer parameters and hurdle likelihoods. The source pins record the R source, native library, drivers, fixture and output files.

## 6. Tests of the Tests

The focused positive component reproduces the independent native positive-only fit at identical parameters. The zero-only holdout has the training-rate Bernoulli mass as its full score. A separate held case exercises a positive combined score. In the all-fail case, every required row survives and the automatic shortcut's error contains the same fold table.

On the archived matched-zero fixture at ranks `(0,1)`, fold one, changing a held proportion from 0.307070430483399 to 0.459128592879206 moved the score by 0.656599077074532. Changing a held zero to 0.5 moved it by 0.629950713050221. Both training reruns reproduced the archived endpoint exactly. Native parameters and precisions, observations, masks, occurrence estimates and the training log likelihood of −238.31490252363903 were identical. The perturbation run took 36.11 seconds.

## 7a. Issue Ledger

G31e adds the structured two-source route to the existing logit-logit Delta Beta specification. The scalar and fixed-coordinate G31 checks supplied the observed-curvature evidence that this route uses. The package source still keeps the dedicated positive Beta fitter and its diagnostics.

## 8. Consistency Audit

The input validator accepts measured zeros plus values from `1e-12` through `1 - 1e-12`. It removes zeros from the positive fit after constructing the original measured mask. Hurdle log likelihood and AIC/BIC use the combined likelihood and add one free occurrence intercept per trait. The legacy Beta descriptor's direct refusal and both count hurdle APIs were checked in the focused run. The startup message matched the G30 message byte for byte.

## 9. What Did Not Go Smoothly

The new tests initially reached the intended unsupported structured-family boundary. The change belongs before the native family dispatch so the positive fitter and legacy direct refusal retain their previous behavior.

## 10. Known Residuals

The work is a local R package change. Full all-platform package checks, release, tutorial changes and independent cross-language verification of the public fits are separate.

## 11. Team Learning

Memory receipt: exact-source and file-lease checks preserved the G30 worktree and scoped production edits. The measured G31 component receipt guided the endpoint and mask comparisons.

Golden Set: measured versus positive likelihood basis, signed held scoring, fitted trait precision, support errors, zero-only holdout and required-fold failure.

## 12. Cross-Product Coverage

This covers named native Laplace rank selection with logit-logit hurdle Beta, trait-specific positive precision, and the specified replicated two-source covariance design. It does NOT cover ordinary non-rank hurdle Beta fitting, exact-one outcomes, latent occurrence, other link pairs, general hurdle prediction, inference or calibration.
