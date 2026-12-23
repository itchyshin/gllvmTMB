# Session handoff to Claude for generalized AGHQ

Meta: 2026-12-21 · Codex to Claude · context percent unavailable

## Critical context

The goal is AGHQ support for non-Gaussian gllvmTMB families wherever
model structure, computation, and validation permit it. Track admission,
numerical accuracy, parameter recovery, and interval calibration separately
for each family and model structure. Use the existing `aghq` control and
existing public interfaces wherever possible.

Claude owns the generalized design and evidence map. Codex owns the
approved rank-one Poisson interval study, which starts only after both
rank PRs land on main. The paired rank lane owns #2158, Julia #2079,
their CI, the selector and rank tutorial, and Pages. Check ownership
before claiming paths or starting compute.

## What was accomplished

- [#2152](https://github.com/itchyshin/gllvmTMB/pull/2152) added opt-in
  nested AGHQ for complete rank-one Poisson log-link panels with free
  trait-specific variances and at least three traits.
- [#2154](https://github.com/itchyshin/gllvmTMB/pull/2154) added
  `aghq_psi_profile()`. Its profiles agreed with direct integration
  within 1.46 × 10⁻⁷ log-likelihood units across 33 points.
- [#2155](https://github.com/itchyshin/gllvmTMB/pull/2155) recorded the
  36-panel pilot. Both AGHQ and Laplace excluded zero in two of 12
  moderate positive cases at the candidate cutoff. AGHQ-POIS-01 remains
  partial. The pilot measured retention of individual values.
- Eligible complete rank-two Bernoulli logit fits have a fully adapted
  gradient. Wald calibration remains partial. Use the validation
  register and the July AGHQ studies for the scope of other routes.

## Current working state and landing ledger

| Item | State | Evidence and resume path |
|---|---|---|
| Rank-one Poisson implementation, profile, pilot receipt | LANDED | #2152, #2154, #2155 on main |
| R #2158 and Julia #2079 | CARRIED-OVER, protected | Live CI in paired rank lane. Run `gh pr view 2158 -R itchyshin/gllvmTMB` and `gh pr view 2079 -R itchyshin/GLLVModels.jl` to refresh |
| Approved rank-one interval study | CARRIED-OVER, protected | Codex owns execution. Read the pilot receipt and wait for Codex results before claiming calibration |
| Generalized AGHQ design | OWED | Claude can start read-only reconnaissance now, then write its plan in a clean owned worktree |
| Other local work | CARRIED-OVER, protected | Landing gate on the detached checkout reports ten untracked paths and unrelated unpushed branches. Run `git status --short --branch` and `~/shinichi-brain/tools/handoff_gate.sh <repo>` to inventory them. Leave them with their owners |

FINDINGS-OF-RECORD: none. The numerical findings above are on main.

## Key decisions and rationale

For independent sites with one observation per trait, free diagonal
trait effects can be integrated one at a time conditional on the shared
scores. The outer integration is then over the latent rank. Check this
factorization for each proposed design. Structured priors or multiple
tiers can couple sites and require a separate design. An available
family likelihood does not by itself establish a feasible quadrature
route.

## Next immediate steps

1. Shannon runs lane preflight and checks active lane pointers. Jason
   or Luna inventories current routes, tests, and the July prototypes.
   Start with the register, `dev/aghq-scope/02-coverage-claim-verdict.md`,
   `dev/aghq-families/`, and `R/aghq-poisson-unique.R`.
2. Ada, Gauss, and Noether turn that inventory into a matrix of family
   and link, latent rank, free uniqueness, response masks, and grouping
   structure. For each row record fitting admission, numerical oracle,
   recovery evidence, uncertainty evidence, and measured compute cost.
   Identify gaps before proposing extensions.
3. Specify rank-two Poisson with free uniqueness as the first candidate
   extension. Compare fixed-parameter likelihoods and fitted optima
   against independent direct integration on tiny panels. Exercise the
   rank-one and zero-uniqueness limits, boundary estimates, node-order
   sensitivity, and loading sign or rotation before comparing covariance.
   Then compare with Laplace on matched datasets and count all failures.
4. Fisher defines the statistical gates and chooses the next family
   using the evidence matrix. Prefer one family with a clear independent
   comparator. Grace verifies portability and fit cost. Melissa
   reconciles planned and actual scope, source commits, denominators,
   and deviations. Rose checks that claims match the surviving evidence.

## Blockers, gotchas, and execution boundaries

Overnight work can produce the inventory, mathematical design, and
acceptance ledger, plus a standalone numerical smoke test if ownership
is clear. Keep simulation and timing on Totoro. Use
`ssh -o BatchMode=yes totoro 'hostname; command -v Rscript'` to check
the toolchain. Time a tiny case before choosing the campaign size.
GitHub Actions runs package checks and docs only.

Treat flat profiles and boundary estimates as statistical evidence,
even when quadrature agrees with the oracle. Keep AGHQ-POIS-01 partial.
Show Shinichi results before changing `confint()` or expanding public
claims. Preserve the selector, rank tutorials, and Pages ownership.

## How to resume

Fetch the handover branch and read this file from that branch. Run
preflight, inspect git status and recent history, and reconcile every
item as OWED, DONE, RETRACTED, or PROTECTED.

Read AGENTS.md and docs/dev-log/handover/2026-12-21-claude-general-aghq-handover.md. Run the handover rehydration steps, reconcile them with the current git state, then continue only the OWED Next Immediate Steps.
