# After Task: residual SD lower limit, ordinal and profile warnings, bridge gaps

**Branch**: `claude/item13-r-20261225`
**Date**: `2026-12-25`
**Roles (engaged)**: `none dispatched; one agent did the work`

## 1. Goal

Carry out item 13 of the maintainer's decision D-388: remove the 1e-6 lower
limit on a fixed residual SD (#2050), warn on a better profile optimum (#1924)
and on unused top levels (#1397), and record the bridge gaps (#488). Issue #954
stays parked.

## 2. Implemented

- PR #2190 merged whole. It holds the #1924 and #1397 warnings and further
  ordinal, multinomial, nbinom1 and phylogenetic-signal repairs.
- PR #2197 merged, with one limit on it: the lower limit goes for Gaussian
  traits and stays for lognormal traits.
- The phylogenetic-signal warning of #2190 about the 1e-6 limit is removed with
  its test and text. In its place, the error for a fit that fails at every
  start says to divide a tiny Gaussian response by its SD.
- With the residual SD fixed, a Gaussian response with an SD below 1e-3 and an
  optimiser that did not converge, the fit stops with the same advice. Before
  this repair it returned SDs at least 1e4 times too large.
- With the residual SD fixed, an all-Gaussian maximum-likelihood fit has a
  lowest possible objective. A restart below it is rejected, also when the
  optimiser reports success. If every restart is rejected, the fit stops with
  the error for failed restarts.
- `.gllvm_julia_expected_capability_drifts()` lists the 13 bridge gaps.

## 3. Files Changed

Beyond the two pull requests: `R/fit-multi.R`, `R/extract-omega.R`,
`R/output-methods.R`, `R/phylo-signal-ci.R`, `R/profile-derived.R`,
`R/profile-derived-curves.R`, `R/julia-bridge.R`, `man/VP.Rd`,
`man/extract_proportions.Rd`, `man/profile_ci_phylo_signal.Rd`, `NEWS.md`,
`vignettes/articles/where-does-the-tree-go.Rmd`,
`docs/design/35-validation-debt-register.md`, and the tests
`test-sigma-eps-autosuppress-floor-2050.R`,
`test-phylo-signal-profile-full-h2.R`, `test-julia-bridge.R`. No example code
changed.

## 3a. Decisions and Rejected Alternatives

- Lognormal traits keep the limit. Their residual SD is on the log scale, which
  has no units. Removing the limit there, as #2197 did, stopped fits converging.
- The starting values of the observation-level and phylogenetic terms were not
  rescaled. That would change ordinary fits and is a separate decision.
- The non-converged fit is an error, not a warning: in 504 fits every one of the
  46 non-converged fits was unusable, and rescaling the response loses nothing.
- The lowest possible objective is not applied to REML fits, fits with other
  families, `mi()` predictor models, or fits with priors on fixed effects or
  kernel SDs. Their objectives have other terms. None of the REML fits tried
  (spatial, response SD below 1e-3) came back with a wrong answer and code 0;
  the others were not tried.
- The bridge list records gaps. Admitting a route in R was not asked for.

## 4. Checks Run

See `docs/dev-log/check-log.d/2026-12-25-item13-residual-floor-bridge-gaps.md`.

## 5. Tests of the Tests

The units test of #2050 covers multipliers at which main gives wrong SDs
(measured on main). It compares the total covariance; the version in #2197
compared the loadings part, whose correlations with one factor are always 1 or
-1. The spatial test uses two data sets in which one restart runs away; without
the check on the objective it fails with SDs up to 7.6e7. On a system where that
restart does not run away it still checks the SDs. The bridge test fails if R admits a listed route and the list is not updated.

## 6. Consistency Audit

The scan is in the check-log entry.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

#2050, #1924, #1397, #488 and #954 inspected. Nothing was posted or closed.

## 8. What Did Not Go Smoothly

#2190 and #2197 merge without a text conflict but contradict each other. The
first version of the lognormal behaviour came from #2197 unmeasured; the
comparison over units showed that it was worse than main. The first comparison
used one data set per model and missed the absurd two-level fits; an independent
review found them. That repair looked only at the optimiser code; a second
review found a spatial fit with code 0 and SDs 1e8 times too large, and the
comparison that followed found a weighted one.

## 9. Team Learning (per AGENTS.md Standing Review Roles)

No review role was dispatched. The change to the fixed residual SD still needs
a likelihood review before merge.

## 10. Known Limitations And Next Actions

- A Gaussian model with an observation-level `latent()` or `indep()` next to any
  other random term can stop when the response is in tiny units: often near an
  SD of 1e-5 for a site-level `latent()` or `dep()`, a random slope or a
  phylogenetic term (single data sets already at 3e-5), and near 1e-6 for a
  random intercept, a spatial term, or REML without a further term. On main it returned an answer, usually
  within a few per cent at 1e-5 and increasingly wrong below that. The response
  has to be divided by its SD.
- With `REML = TRUE`, `spatial_indep()` next to an observation-level `latent()`
  does not converge for a response SD below about 3e-3, on main as well, where
  the SDs are 2 to 83 times too large from a multiplier of 3e-4 down. Below an SD of 1e-3 this
  is now an error. Between 1e-3 and 3e-3 the fit is still returned, with
  `not_converged` in its status and SDs up to 22% off, as on main.
  `spatial_latent()` + `indep()` with REML stops in 2 of 8 data sets at 1e-4 and
  4 of 8 at 1e-5, where main was right to about 1%.
- The check on the objective catches only impossible values. A fit that is
  wrong but possible, with code 0, would pass; none was found.
- The fixed residual SD is still 1/1000 of the pooled SD of all traits on the
  raw scale, so it can be large for one trait when trait scales differ widely,
  and for lognormal traits it still depends on the raw scale.
- With a response multiplied by 1e6 one model stops at a slightly different
  solution, on main as well.
- The rest of #1477 (live bridge differences other than the list) is untouched.
