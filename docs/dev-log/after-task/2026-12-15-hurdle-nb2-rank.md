# Hurdle NB2 rank selection in R

## 1. Goal

Fit and compare the phylogenetic and ordinary ranks of the factorized hurdle NB2 model, including one positive-count size and one occurrence intercept per trait.

## 2. Implemented

`hurdle_nbinom2()` works with the named `select_lv()` grid and the `gllvmTMB()` rank shortcut. The count component uses the native zero-truncated NB2 fitter and whole-group score, including its fitted-size diagnostic and signed observed curvature. The selected fit exposes the native count fit, Bernoulli estimates, and original measured and positive-count masks. Standard `logLik()`, `nobs()`, `family()` and print methods use the hurdle fit.

Measured zeros contribute to the occurrence likelihood and to the measured cell and group bases for BIC. Only positive counts enter the count model. Whole-group cross-validation retains measured, positive, zero and missing counts, and every failed required fold.

## 3a. Decisions and Rejected Alternatives

The occurrence model is the same intercept-only Bernoulli model used for hurdle Poisson. The count part dispatches to native truncated NB2, keeping the fitted per-trait sizes and retaining the existing size, rate and Laplace diagnostics. The two hurdle fit classes share the same public methods and carry their family identifiers separately. The existing delta-truncated NB2 descriptor retains its previous routing.

Assumptions made without asking: none. The lane brief specified the family marker, both archive inputs, and the public and fitted-point gates.

## 4. Files Touched

- `R/hurdle-poisson-rank.R` adds the NB2 family and shares the two hurdle result methods and held scorer.
- `R/select-lv-structured.R` and `R/gllvmTMB.R` recognize either rank-only hurdle marker.
- `R/select-lv.R`, `NAMESPACE`, `man/hurdle_nbinom2.Rd`, `man/gllvmTMB.Rd`, and `man/select_lv.Rd` document and expose the new family.
- `tests/testthat/test-select-lv-hurdle-nb2.R` exercises the measured likelihood, per-trait size, BIC and all-zero held fold.
- This report records the local handoff. Drivers, source pins, logs and tables are kept in the worktree's ignored `.unlazy/g30-r-hurdle-nb2/` directory.

## 5. Checks Run

The R source base is `d319c3efb1e7514367051cd5872e7b5c50ae3d87`. The native binary came from that pinned checkout after the compiled sources, headers and Makevars matched byte for byte.

The isolated one-thread RED exited 1 in 2.65 seconds, with both new tests failing because `hurdle_nbinom2()` was absent. The focused run passed 196 assertions in 67.32 seconds with zero failures, errors or warnings. This includes 27 NB2, 56 Poisson and 113 family-constructor assertions. The five adjacent native truncated-NB2 tests passed 54 assertions in 18.26 seconds.

A clean development namespace exposes both hurdle markers and all four S3 methods for each. Roxygen regenerated the three affected help topics and the Rd checks passed. The startup message matched the G29 message byte for byte. An ordinary multivariate call still rejects `delta_truncated_nbinom2()` with the existing unsupported-family diagnostic.

The archived occurrence-mask boundary run took 91.76 seconds with explicit and shortcut verification. Its rank-zero candidate retained all 392 measured outcomes, 219 positive counts and 25 free parameters. The likelihood was −780.918497727133. The Poisson-limit size diagnostic was retained for the full fit and every required fold, so the grid had no winner. The shortcut returned the same failure tables. Each fold retains 294 training and 98 held measured cells.

On the matched-zero fixture, all four BIC candidates qualified on 784 measured outcomes with 30, 34, 35 and 39 free parameters. BIC chose `(0,1)` at 3461.44292472146. All 16 required held scores qualified, and blocked CV chose `(0,2)` at 1657.12073359469. Each fold used 588/196 measured cells and 294/98 positive counts. Against the separately run R component reference, the maximum differences were `1.00e-11` in fitted likelihood, zero in BIC, and `1.03e-12` in held score.

The one-thread principal archive and shortcut rerun took 801.37 seconds, below the 25-minute cap. Both entry points returned identical candidate and fold tables, selected ranks, occurrence estimates, masks, native parameters and log likelihood. The 80 archived training sizes range from 0.37815828933 to 9.83377864260. The largest native outer gradient was 0.00011554920949. The source-pin receipts cover the R code, native DLL, drivers and archived input files.

## 6. Tests of the Tests

The focused success fixture compares the native count parameters and likelihood to a separate positive-only native fit. A held fold with only measured zeros isolates the Bernoulli held score while preserving its original measured size and group basis.

On the matched-zero fixture at ranks `(0,1)` and fold one, changing one held count from one to three moved the held score by −0.619174102880379. Changing one held zero to two moved it by −1.99402165298829. Both reruns reproduced the archived endpoint, retaining bit-identical native parameters, per-trait sizes, objective, observations, masks, occurrence rates and training likelihood of −1212.5321592827904. The perturbation run took 60.24 seconds.

## 7a. Issue Ledger

G30f adds the replicated structured NB2 route. The boundary fixture uses its original 392 measured responses and 219 positives. The separate matched-zero fixture uses all 392 positive counts in its count model and 784 measured responses in its occurrence model.

## 8. Consistency Audit

The family selects the existing truncated-NB2 route. The full-fit and fold evaluations use the native per-trait sizes. The legacy descriptor and hurdle Poisson entry points are exercised by the focused and constructor regressions.

## 9. What Did Not Go Smoothly

The first synthetic success fixture reached the heavy-tail cutoff for trait one in both the direct truncated-NB2 fit and the combined hurdle fit. Using a less extreme simulated size produced an interior estimate and preserved the existing diagnostics. The original archive inputs were kept intact. The first Rd generation reported unresolved links to the new topic. The rerun with the generated topic present resolved those links.

## 10. Known Residuals

This is a scoped local implementation. The release, tutorial, independent cross-language replay and full package checks are separate. The report structure passed its local check. The repository also carries inherited acceptance ledgers for response information and temporal AR1.

## 11. Team Learning

Memory receipt: exact-source and file-lease checks protected the G29 worktree and other lanes. The fixed-coordinate alignment supplied the observed-curvature requirement and guided reuse of the native truncated-NB2 fit and score.

Golden Set: named rank diagnostics, typed model methods, all-zero held scoring, legacy constructor behavior and frozen paired fixture accounting.

## 12. Cross-Product Coverage

This covers unweighted native Laplace fitting and selection for the single hurdle NB2 family with replicated two-source covariance and independent occurrence intercepts. It does NOT cover direct non-rank hurdle fitting, mixed hurdle families, latent or covariate occurrence models, general hurdle prediction, inference or calibration.
