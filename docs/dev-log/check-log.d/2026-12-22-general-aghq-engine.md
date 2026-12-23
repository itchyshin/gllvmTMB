# General nested AGHQ engine: checks

Goal: Fit Poisson with two or three factors, and binomial logit with at
least two trials and one to three factors, by quadrature with free unique
variances, through the existing `gllvmTMBcontrol(aghq = k)`.

Commands:

- `Rscript --vanilla dev/aghq-general/gates.R <G1 ... G11>`, output in
  `dev/aghq-general/gates.log`. All met except G7.
- `dev/aghq-general/suite/fullsuite.R` on Totoro, one process per test file: 862
  files, 37,144 checks passed. Four files that need git history were run in the
  worktree and passed.
- `R CMD build --no-build-vignettes`, then
  `R CMD check --no-tests --ignore-vignettes --no-manual` on Totoro: 0 errors,
  0 warnings, 1 note already on `main` (`tail` in
  `R/named-kernel-psi-bootstrap.R`).
- `dev/aghq-general/optimum-gate.R 20 20 4` and `24 20 1,2,3` on Totoro: fits
  within 1e-3 of an independent optimum on 20, 19, 20 and 19 of 20 datasets.

G7, not met: 450 datasets with three random restarts each: none did better,
but 96 had a restart that stopped more than 1e-4 short, and none was labelled.

Claim boundary: AGHQ-POIS-01 stays partial. Nothing here supports standard
errors, intervals, missing cells, other families or structured terms. The
register, NEWS, help pages and articles were not changed.

To the rank-one Poisson interval lane: the API patch on this branch adds one
refusal at the top of `aghq_psi_profile()` for fits from the new route, and
gives rank-one fits the shared `fit$aghq` fields (`R/aghq-poisson-unique.R`).
Estimates and profiles for rank-one Poisson fits do not change. If you edit
either file, expect a small merge.
