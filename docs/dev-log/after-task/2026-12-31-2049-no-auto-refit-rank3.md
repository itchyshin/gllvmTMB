# After task: no automatic AGHQ refit with 3 latent variables (#2049)

## Scope

When the Laplace-accuracy audit would trigger the automatic AGHQ refit and
`d_B >= 3`, return the Laplace fit with a warning instead. Ranks 1 and 2 and
explicit AGHQ requests are unchanged. No likelihood or TMB change. This partly
reverses the #1389 decision; see `docs/dev-log/decisions.md`, 2026-12-31.

## Outcome

* Warning class `gllvmTMB_laplace_auto_refit_skipped`, naming
  `gllvmTMBcontrol(aghq = 9)`. `fit$laplace_auto_refit$skipped` is
  `"latent_rank"`. The older one-line optimism warning is not repeated.
* `select_lv()` and `latent(d = "auto")` do not compare a flagged fit.
* The audit covers at most 3 latent variables, so "3 or more" acts at 3.

## Checks

* `test-issue-2049-no-auto-refit-rank3.R`: 8 failures and 1 error without the
  change, 17 passes with it.
* Manual check, binomial probit, 60 units, 6 traits, d = 3, audit 8.0 units:
  on main the default fit refitted (222 s); explicit
  `gllvmTMBcontrol(aghq = 9)` gave the same objective.

## Follow-up

The explicit request is as slow and as memory-hungry as the old default.
Draft PR 2276 (speed) is separate and not used here.
