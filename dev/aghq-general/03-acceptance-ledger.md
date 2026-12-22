# Generalized AGHQ: acceptance ledger and reconciliation

> **Superseded on the evening of 21 December.** The approved plan set its own
> gates; `gates.R` checks them and the after-task report of 22 December gives
> their results. The gate numbers and marks below are the earlier proposal. In
> particular, the approved mark for the fitted optimum is 1e-3 on 18 of 20
> panels, looser than the 1e-5 proposed here.

Status: planning note. Thresholds below are proposals for Shinichi to
confirm before any campaign. They are fixed here so that later results are
judged against numbers written beforehand.

## 1. Reconciliation of the 2026-12-21 handover

Checked at 2026-12-21 against `origin/main` at `0cf23a6b2`. The handover
branch is that commit plus the handover file.

| Handover item | State now | Evidence |
|---|---|---|
| Rank-one Poisson route, profile, pilot receipt (#2152, #2154, #2155) | DONE | All three are ancestors of `origin/main` |
| R #2158 and Julia #2079 | PROTECTED | Both open. #2158: test shards green, coverage shards still running. #2079: mergeable. Not touched |
| Rank-one interval study | PROTECTED | Codex owns it; it waits for both rank PRs. Not started. No calibration is claimed here |
| Step 1: preflight and inventory | DONE | Preflight run; 48 lanes live; lease taken on `dev/aghq-general/` only. Inventory in `01-evidence-map.md` |
| Step 2: evidence matrix and gaps | DONE as a first version | `01-evidence-map.md`. The July recovery studies were summarised, not re-read |
| Step 3: rank-two Poisson design | PARTLY DONE | Design and fixed-parameter checks in `02-rank-two-poisson-design.md`. Fitted optima, boundaries, node order on fits, and the Laplace comparison are OWED |
| Step 4: statistical gates and next family | PROPOSED | Sections 2 and 3 below; needs Shinichi's decision |
| Other local work in the Dropbox checkout | PROTECTED | Ten untracked paths on a detached head at `2eb8caeb4`, well behind main. Left alone. This lane works in `~/local-scratch/lanes/gllvmTMB-general-aghq` |

Retracted: nothing.

Deviation from the handover: the handover's rank-one objective uses a
golden-section search and finite-difference curvature for the outer mode.
The rank-two design uses Newton with analytic moments instead, because a
bracket search does not extend to two dimensions. The two agree to 1e-14 on
the rank-one fixture.

## 2. Gates for rank-two Poisson with free unique variances

A gate marked "report" has no pass mark; the numbers go to Shinichi.

| Gate | Check | Proposed pass mark | State |
|---|---|---|---|
| G1 | Nested rule against direct integration at fixed parameters, at least 20 random tiny panels plus all-zero and large-count cells | Largest panel difference at 15 nodes below 1e-6 | One fixture passes (5e-9). Fixture set OWED |
| G2 | Limits at fixed parameters: zero second column against the shipped rank-one objective; zero unique SDs against a loadings-only reference and against the package's own rank-two loadings-only objective | Below 1e-8, 1e-6 and 1e-6 | First two pass. Comparison with the package's loadings-only objective OWED |
| G3 | Sign flip and rotation at fixed parameters | Sign: rounding error. Rotation at 15 nodes below 1e-6 | Passes |
| G4 | Fitted optimum against an independent optimiser of the direct integral, tiny panels, same starts | Log-likelihood within 1e-5; every entry of `Sigma` within 1e-4 | OWED |
| G5 | Node order on fits: 9, 11, 15 | Log-likelihood change from 11 to 15 below 1e-3; if not, raise the default | OWED |
| G6 | Convergence certificate | Central-difference gradient of the objective below 1e-3 in every free coordinate at the reported optimum, or the fit is labelled not converged | OWED |
| G7 | Restarts from sign-flipped and rotated starts | Same log-likelihood within 1e-4 and same `Lambda Lambda'` within 1e-3, or the fit is labelled multimodal | OWED |
| G8 | Boundaries: share of fits with a unique SD at zero or a collapsed second column, by design cell | Report | OWED |
| G9 | Laplace on matched datasets: error in `Sigma`, bias in unique variances, failures. Every attempt in the denominator | Report | OWED; needs a simulation plan and a timed pre-run first |
| G10 | Cost: fit time on Totoro, one thread, by size | Report | Per-evaluation time measured; fits OWED |
| G11 | Claims | No register row above `partial`; no `confint()`; no NEWS or article text until Shinichi has seen G1 to G10 | Holds |

Stop rules. If G4 fails on any panel, stop and find out why before fitting
more. If more than one fit in ten fails G6 or G7 at nine nodes, do not
proceed to G9 at nine nodes.

## 3. Choice of the next family after Poisson

Recommendation: **binomial with more than one trial, logit link**, rank one
first.

- Its likelihood is log-concave in the linear predictor, so the single-peak
  argument and the algorithm carry over with only the cell term changed.
- It has no dispersion parameter, so the unique variance is the only source
  of extra-binomial variation and does not compete with anything.
- There is an independent comparator beyond direct integration: with the
  loadings set to zero the model is one observation-level random intercept
  per trait, which `lme4::glmer(nAGQ = 25)` fits by adaptive quadrature. The
  same reduction works for Poisson.
- The package already has a direct-gradient Bernoulli route to compare
  conventions with.

Not recommended next:

- One-trial binary and ordinal probit. A cell-level normal effect is not
  separately identified there. These should be refused with that reason.
- NB2, NB1 and Gamma. Each has a per-trait dispersion that explains the same
  excess variation as the unique variance. Expect flat likelihoods; study
  them only after a family without that competition is in hand.
- Tweedie, Student and Beta. The single-peak argument does not hold, so the
  inner rule needs a different safeguard.

## 4. Not covered by this arc

No model was fitted. No recovery, boundary rate, or interval result exists
for rank two. The loadings-only families outside Bernoulli were not
re-examined. Masks, replicates and a second tier have a stated factorisation
status but no check. Nothing in `R/`, `src/`, `tests/`, the register, NEWS
or the articles was edited.
