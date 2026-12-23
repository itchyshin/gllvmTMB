# Private named Poisson blocked rank selection in R

## 1. Goal

Run the G43d R pilot on four rank pairs from two fixed kernels at the same grouping. Audit scored and failed folds on 98 measured counts across 20 groups.

## 2. Implemented

The selector checks the per-trait intercepts, measured cells and named kernels of each training fit. The scorer builds the latent covariance by adding the two named terms, using the effective group kernels including the native 1e-8 ridge. Each trait term is its loading cross-product plus trait-specific variances. The fitted log-Poisson means and latent covariance are used twice, once for the training cells and once for all measured cells. The held score is the difference of those normalized Laplace log likelihoods. Counts retain their Poisson factorial normalizers. The latent covariance extraction disables the link-scale variance used for reporting.

## 3a. Decisions and Rejected Alternatives

The R fit uses the existing native Laplace path and default optimizer. The blocked selector shares the Gaussian named-kernel mapping and calls the existing normalized Poisson scorer. The driver reuses seed 4315 and sorts the rank grid by the original formula order. The fixture accepts a rank pair only when all its fold scores are finite. The selector withholds the winner if any required fold for any candidate fails.

## 4. Files Touched

- `R/select-lv-structured.R` shares kernel mapping and admits the private named Poisson layout.
- `dev/two-kernel-gaussian/check-named-poisson-blocked.R` runs the fixture, refit comparison, exact-point export and failure and scope controls.
- `docs/dev-log/check-log.md` records the verification command and outcomes.
- `docs/dev-log/after-task/2026-12-15-named-poisson-blocked-r.md` is this report.

R source starts at `e65a34514b9c7b03c9373a282340aee27f0ef368`. The test loaded the copied, ignored parent-worktree DLL with SHA-256 `5806bf1bab6c12bdf9c7d27122fd4fbe1d5b406bb2b47619dcff775d3a49cba3`. Both worktrees resolve the native source tree to `029395afd4fa792af1447a6b717167fd120d4392` and have zero tracked native source diff from the base. R 4.6.0 on macOS uses Accelerate BLAS. The driver ran with OPENBLAS, OMP, MKL and VECLIB thread limits all set to one.

## 5. Checks Run

The primary R selector recorded 16 finite held scores in 20.52 seconds. Each rank pair trained on 74/73/74/73 cells and held 24/25/24/25 cells, with 15 training and 5 held groups in each fold. The grid selected (1,1) and refitted 98 cells. The fitting shortcut matched the complete fold table, selected ranks and full-data fit parameters. The independent dense Python replay checked 16 R training points from direct fits. The largest absolute discrepancies were 5.35e-11 for the training likelihood and 4.53e-11 for the held score.

At 15 saved Julia default points, 15 BFGS trial points and 16 retry points, R matched each native training likelihood to 4.50e-12 and each held score to 1.84e-11 or closer. These checks held parameters fixed. The original Julia default and BFGS trial each failed a required fold, while the retry scored all 16.

The focused same-group Gaussian and ordinary phylogenetic-plus-iid Poisson checks passed in 35.57 seconds. All five crossed-Gaussian rank-zero folds reproduced the archived scores within 4.27e-14 in 14.13 seconds. The final and initial R grid and fold CSVs were byte-identical.

The run, command drivers and machine-readable outputs are under the worktree's ignored `tmp/named-poisson-blocked-r/`. The report structure passed. The umbrella closeout check surfaced open iJSDM and temporal-AR1 ledgers outside G43d. The paired independent review belongs to the coevolution G43d gate.

## 6. Tests of the Tests

The fixture driver at the base refused the named model before scoring, with the phylogenetic-plus-iid Poisson layout error. The same primary fixture reached the blocked grid after the R change. Setting the first trait to zero outside fold one preserved the four fold rows, kept three held scores and kept the failing row's measured counts and positive-count diagnostic. The result withheld the winner and refit.

## 7a. Issue Ledger

The branch is private G43d pilot evidence. There was no GitHub action. The paired gate decision remains with the coevolution owner and independent reviewer.

## 8. Consistency Audit

The fitted likelihood and formula grammar remain on their existing native code paths. The R change applies to the shared-group named Poisson route, with a reused mapping for both Gaussian geometries. The fixture refusals cover a fixed observation SD, crossed sources, repeated groups, an additional fixed-effect term, rank two, a missing trait diagonal and NB2. Reader examples, generated help, NEWS, roadmap and the capability register are outside this private change.

## 9. What Did Not Go Smoothly

The first focused Gaussian check caught an eager read of the Poisson training-cell object in the shared scoring closure. The Gaussian fit now uses its original call and the Poisson fit alone builds the per-fold observed mask. The failing regression transcript is retained beside the final run.

## 10. Known Residuals

The installed/native R source reuse is a byte-identity check against the previous pilot artifact. There was no fresh native compile or full package check. Julia's original optimizers each had a required failed fold. Fixed-point score comparison and optimizer agreement therefore answer different questions.

## 11. Team Learning

A distribution can report link-scale variance even though that term is absent from the latent covariance in its likelihood. Reconcile the training likelihood before using the joint density, and keep independent replay, fit selection and scope tests on the same measured mask.

Memory receipt: the gllvmTMB LOAD-FIRST manifest, the lane preflight and path lease, and the canonical exact-source and small-local-compute rules shaped this pilot.

Golden Set: outside the scope of this private numerical fixture. The reproduced base refusal and targeted tests are recorded above.

## 12. Cross-Product Coverage

Covers the measured log-Poisson fixture, shared-group named kernels, four rank-zero/one pairs, four folds and the explicit and automatic R fitting paths.

This does NOT cover crossed Poisson kernels, other families with this grouping, public release, covariance recovery, or broad optimizer agreement.
