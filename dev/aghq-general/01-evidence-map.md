# Generalized AGHQ: evidence map

Status: planning note under `dev/`. It changes no package code, no register
row, and no public claim. Source state: `origin/main` at `0cf23a6b2`
(2026-12-21). Everything below was read from that commit unless marked
otherwise. "None found" means none in the files listed in section 6; it is
not a proof of absence.

Four things are tracked separately for every row, as the handover asks:
whether a fit is admitted, whether the integral has been checked against an
independent calculation, whether parameters are recovered, and whether
intervals are calibrated.

## 1. Routes that exist on main

| Route | What it integrates | Admission (all must hold) | Gradient used by the optimiser |
|---|---|---|---|
| A. Loadings-only tensor rule | The `d` shared scores per site (`z_B` only) | `aghq = k >= 2` or `"auto"`; one ordinary unit-tier `latent(..., unique = FALSE)`; `z_B` is the only random block; no predictor-informed scores; no `mi()`; no multinomial, zero-inflated, censored Poisson or cover rows; structural gate finds treewidth at most 4 | TMB tape with the adaptation point held fixed; convergence is certified on that inner gradient (issue #1776) |
| B. Rank-two Bernoulli logit, direct gradient (AGHQ-BIN-02) | Same integral as A with `d = 2` | Route A plus `k >= 4`, multistart on, `aghq_ridge = Inf`, default schedule and optimiser, no fixed-effect priors, no loading constraints | Analytic gradient that includes the motion of the nodes (`R/aghq-binary.R`) |
| C. Nested rank-one Poisson (AGHQ-POIS-01) | One shared score and one unique effect per cell, nested | Explicit numeric `k`; Poisson log link on every row; one ordinary rank-one block with free unique variances; at least three traits; complete panel with exactly one observation per site and trait; unit weights; no priors, maps, REML or `mi()` | Central differences inside L-BFGS-B; no standard errors |

Modifiers on route A: the loading ridge (`aghq_ridge`, default 2, and the
experimental `"auto"` scale, MIS-36) and coefficient priors (FE-PRIOR-01).
Response masks compose with route A (`test-aghq-missing-response.R`,
Bernoulli and Poisson). Route C refuses masks.

Requests outside these routes return a Laplace fit with a warning that names
the reason. Rank-two Poisson with free unique variances is currently a
tested refusal (`test-aghq-poisson-unique.R`).

## 2. Evidence matrix: latent block with free unique variances

This is the package default for ordinary `latent()`, and the direction of the
generalized design. "Nested" means the route C factorisation: with one
observation per site and trait and independent unique effects, each cell has
its own scalar integral conditional on the shared scores.

| Family, link | Rank | Admission | Independent check of the integral | Recovery | Intervals | Measured cost |
|---|---|---|---|---|---|---|
| Poisson, log | 1 | Admitted (route C) | Yes. Direct integration at fitted and fixed values, 1.5e-14 at 25 nodes; fitted optimum matched an independent optimiser to 1e-6 in loadings | Pilot only (12 datasets per site count) | None. Profile diagnostic agrees with direct integration to 1.46e-7; 36-panel pilot found zero ruled out in 2 of 12 moderate cases for both AGHQ and Laplace | 0.02 s per evaluation at 200 sites, 5 traits, 15 nodes (this note) |
| Poisson, log | 2 | Refused (tested) | Design smoke test only, at fixed values: 5e-9 at 15 nodes (section 4 of the design note) | None | None | 0.07 s per evaluation with gradient at 9 nodes, 0.24 s at 15 nodes, 200 sites, 5 traits |
| Poisson, log | 3 or more | Refused | None | None | None | Not measured; cost grows as `k^rank` |
| Binomial, more than one trial | 1, 2 | Refused | None | None | None | None |
| Bernoulli (one trial), any link | any | Refused | Not applicable: a cell-level normal effect on a single binary outcome is not separately identified, so this row should stay refused | | | |
| Ordinal probit or logit | any | Refused | Same identification problem for probit; logit not examined | | | |
| NB2, NB1, Gamma (log) | 1, 2 | Refused | None | None | None | None |
| Gaussian, lognormal | any | Laplace is exact; AGHQ adds nothing | | | | |
| Beta, Tweedie, Student, delta, truncated counts | any | Refused | None | None | None | None |
| Multinomial, zero-inflated, censored Poisson, cover | any | Refused by name | None | None | None | None |

## 3. Evidence matrix: loadings-only block (route A and B)

| Family, link | Rank | Independent check of the integral | Recovery | Intervals |
|---|---|---|---|---|
| Bernoulli logit | 1 | Brute-force integral at fixed values (`test-aghq-golden.R`) | No citable number. The July comparisons (the 3,200-site table and the 954-fit ridge table) were retracted in `docs/dev-log/decisions.md`: they came from an R prototype that did not reproduce the shipped AGHQ fit | None found |
| Bernoulli logit | 2 | Nested brute-force integral at fixed values; analytic gradient tested against differences (`test-aghq-sods.R`) | As above, plus the v0.9.3 replication (1,000 datasets): mean slope error +0.39 at 100 sites | Partial. Fully adapted Wald intervals covered 241 of 250 at 250 sites; package-reported intervals were missing in 222 of 1,000 attempts |
| Bernoulli probit | 1 | Three fits compared with direct quadrature under coefficient priors; one did not converge | None found | None |
| Poisson log | 1, 2 | Null control only: a nine-node fit agrees with Laplace | Ten seeds at 200 sites, 6 traits, rank 2: no gain over Laplace | None found |
| NB2 | 2 | None found | Ten seeds, same cell: no gain | None found |
| Gamma | 2 | None found | Ten seeds, same cell: no usable fits | None found |
| Gaussian | any | Exact; used as the positive control | Control only | Not applicable |
| Ordinal probit | 1, 2 | None found. The source records that the old probability floor was replaced; not re-measured here | None found | None found |
| The remaining admitted families | any | Finite objective at shifted nodes only (July probe) | None found | None found |

Two caveats on this table. The July recovery numbers were measured before
several later changes to the outer loop, so they describe that engine. And
the ten-seed family rows are too small to rank families.

## 4. Structure axes

| Structure | Does the integral still split into small pieces? | State |
|---|---|---|
| One site-level block, complete panel | Yes | Routes A, B, C |
| Missing responses, loadings-only | Yes; a masked cell contributes nothing | Admitted and tested for two families |
| Missing responses, nested route | Yes; a masked cell drops out of the product | Refused today; small extension, needs its own check |
| Replicate observations per site and trait, nested route | Yes; the scalar inner integral gains one factor per replicate | Refused today; inner mode equation changes |
| Non-unit weights | Becomes a weighted pseudo-likelihood | Refused; keep refused |
| A second within-site tier (`unit_obs`) | Blocks grow with the number of observations per site | No design |
| Any crossed or ordinary `(1 | group)` effect | No; one group effect joins many sites (July probe: 20 blocks of 4 became 4 blocks of 21) | Gate sends to Laplace |
| Phylogenetic, animal, kernel, spatial, temporal sources | No; the field is one connected block | Gate sends to Laplace; a different estimator would be needed |
| REML | Not well posed | Hard exclusion |
| Continuous missing predictors | Enlarges each block | Refused |

## 5. Gaps, in the order they block the generalized goal

1. No admitted rank above one with free unique variances, for any family.
   This is the largest gap because free unique variances are the default.
2. No interval method for any nested fit. The rank-one study is owned by
   Codex and has not started.
3. Outside Bernoulli, the loadings-only route has almost no independent
   check of the integral and no recovery evidence beyond ten seeds.
4. Route A's optimiser certifies convergence on a gradient that omits the
   motion of the nodes (issue #1776). Route B fixes this for one family.
   Any new route needs a stated answer to the same question.
5. Masks and replicates are refused by the nested route although the
   factorisation survives both.
6. Which families make sense with cell-level unique variances is a
   statistical question that the admission code does not yet encode:
   one-trial binary and ordinal probit should be refused for identification,
   and NB2 or Gamma carry a dispersion parameter that competes with the
   unique variance.

## 6. Files read

`docs/design/35-validation-debt-register.md` (rows AGHQ-BIN-02, AGHQ-POIS-01,
MIS-36, FE-PRIOR-01); `R/aghq-control.R`, `R/aghq-gate.R`,
`R/aghq-binary.R`, `R/aghq-poisson-unique.R`; the eligibility chain in
`R/fit-multi.R` (lines 9379 to 9505); `tests/testthat/test-aghq-*.R` titles
and the Poisson test in full; `dev/aghq-scope/01`, `02`, `04`;
`dev/aghq-families/family_spec.R`; `dev/aghq-evidence/19-family.log`; the five
December receipts under `docs/dev-log/check-log.d/`. The other
`dev/aghq-evidence/` studies were taken from the summaries in `CLAUDE.md` and
the source comments, not re-read.

## Correction, 21 December 2026 (evening)

An earlier version of this map quoted two July results as evidence. Both were
withdrawn in the project's own decision log and are now struck. The one-node
agreement of 1.4e-9 from the July spike is also not quadrature evidence,
because one node is the Laplace rule.
