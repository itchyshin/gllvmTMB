# Plan: faster Gaussian REML fits in gllvmTMB (for Shinichi's approval)

Date: 2026-12-28. Status: **slices 1 and 2 done, nothing built**. Companion of GLLVModels.jl issue 2172.

## In one paragraph

gllvmTMB finds the REML estimates with `nlminb()`, which has to learn the shape of the likelihood step by step. We can hand it that shape, the average of observed and expected information, computed in R. The answer does not change, because the likelihood is still TMB's. In a trial on 9 simulated datasets, whole fits took 63 to 80 percent less time. Users would change nothing in their code.

## Evidence

Whole `gllvmTMB(..., REML = TRUE)` calls, with default restarts and standard errors, on Totoro with one thread. The package's optimiser call was replaced in memory only (`dev/aireml-timing/whole.R`). 200 units, 2 axes, `latent(..., unique = FALSE)`, trait intercepts and one shared slope, 3 datasets per size.

| Traits | Now, median | With curvature, median | Times faster |
|---|---|---|---|
| 10 | 0.91 s | 0.27 s | 3.4 |
| 20 | 2.78 s | 0.57 s | 4.9 |
| 40 | 6.47 s | 1.49 s | 4.3 |

The objective at the end is the same to within 2e-7 in all 9 datasets, and all fits converged. The formulas match derivatives of the TMB objective to 1e-8 at 5 and 10 traits.

The evidence is narrow: the trial model is not the default one. Ordinary `latent()` also has a unique variance per trait (Psi), and ML, not REML, is the default. Neither has been tried.

## What would be built

1. `R/gaussian-curvature.R` (new): the curvature matrix for the admitted models, from the parameters, the response and the fixed-effect design.
2. `R/fit-multi.R`, two places: `.gllvmTMB_nlminb_call_args()` passes the matrix to `nlminb()` as `hessian`, and the call in `run_one()` supplies it only when the model is admitted.
3. A record in the fit of whether the curvature was used, and a switch in `gllvmTMBcontrol()` to turn it off.

No change to `src/`, the likelihood, the formula grammar or the standard errors.

Models admitted at first: Gaussian identity link, one `latent()` term on `unit`, complete data, one row per unit and trait, one residual SD, unit weights, no penalty, no fixed or mapped loadings. Every other model keeps today's search. The check is a list of what is allowed, so a new feature is excluded until someone adds it.

If the search goes wrong (matrix not finite, no convergence, error), that restart is run again with today's search.

## Slices

| # | Slice | Passes when | Time |
|---|---|---|---|
| 1 | Add Psi to the formula; trial on the default `latent()` in REML | matches derivatives of the TMB objective to 1e-6; whole fits at 20 and 40 traits at least one third faster | 30 min |
| 2 | Trial for ML, the default, where the fixed effects are also searched | same two rules | 30 min |
| **Stop A** | **Shinichi sees 1 and 2 and chooses REML only, or REML and ML** | | |
| 3 | Build, admission list, record and switch | unadmitted models give identical results to `main` | 60 min |
| 4 | Tests | same likelihood as today's search to 1e-6; covariance to 1e-3; Psi near zero, too many axes, very small and very large responses; faults put in on purpose are caught | 45 min |
| 5 | Fresh review that tries to break it | findings fixed | 20 min |
| 6 | Full tests and `R CMD check --as-cran` on Totoro, NEWS, Design 43, after-task report, draft pull request | clean | check time |
| **Stop B** | **Shinichi decides on merging and on the default** | | |

About one hour to Stop A, then about two hours plus the check.

## Risks

- A unique variance (Psi) heading to zero makes the log scale flat. I expect trouble there first, so slice 1 tests it.
- Another path can end at another maximum. Fits are compared by likelihood, and restarts stay as they are.
- Messages from `nlminb()` can change. The tests compare the convergence status on hard cases.
- Several lanes are open and may edit `R/fit-multi.R`. I would claim the file and rebase just before the pull request.

## Wording

Design 43 allows AI-REML language only for exact Gaussian REML. For ML the same idea is average-information or scoring steps, not AI-REML. This plan makes no claim about non-Gaussian families.

## Results of slices 1 and 2 (2026-12-28)

`dev/aireml-timing/trial2.R`, Totoro, one thread, one run per fit, 3 datasets per size. The formula now covers a unique variance per trait and, for ML, the fixed effects. It matches differences of the TMB gradient to 1e-6 or better in all four model types.

Ordinary `latent()` (with Psi), whole fit, median seconds:

| Traits | REML now | REML new | Times faster | ML now | ML new | Times faster |
|---|---|---|---|---|---|---|
| 10 | 2.90 | 0.84 | 3.5 | 1.87 | 1.03 | 1.8 |
| 20 | 11.89 | 2.52 | 5.1 | 4.66 | 2.64 | 1.8 |
| 40 | 37.31 | 7.38 | 5.3 | 12.68 | 8.54 | 1.5 |

"New" is the exact second derivative (2 AI - E + T). The average information AI + T/2 is about as fast. In these 18 fits every version ended at the same objective within 5e-7. ML at 40 traits only just meets the one-third rule: 33 percent.

In ML the search is no longer the slow part. At 20 traits it fell from 2.17 s to 0.24 s, while `TMB::sdreport()` takes 2.4 s in both. Faster standard errors would be separate work.

Hard cases: 40 datasets with 6 traits and 40 units, half with large loadings, in four model types. Without Psi all versions agree. With Psi, different searches sometimes end at different local maxima, by 0.01 to 0.87 log-likelihood units:

| Search | REML: lower than today / higher than today | ML: lower / higher |
|---|---|---|
| Exact second derivative | 0 / 1 | 1 / 2 |
| AI + T/2 | 2 / 0 | 2 / 1 |
| Expected information | 3 / 0 | 3 / 1 |

Expected information also ended without convergence in 22 of 40 datasets with Psi, in REML and in ML. The other searches always converged.

**Choice for the build: the exact second derivative.** It is as fast and the most reliable here. It is a Newton step, not AI-REML, and the text will say so. Forty datasets are too few to call it better than today's search at finding the highest maximum, so slice 4 needs a larger comparison.

## Decision needed

Stop A: build for REML only, for REML and ML, or not at all.
