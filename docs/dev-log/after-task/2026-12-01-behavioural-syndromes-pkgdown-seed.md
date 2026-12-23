# After Task: stabilise behavioural-syndromes pkgdown example

**Branch**: `codex/pkgdown-stable-behavioural-example-20261201`
**Date**: 2026-12-01
**Roles (engaged)**: Grace, Rose

## 1. Goal

Reproduce the current-main pkgdown failure in the behavioural-syndromes article and make the smallest documentation-only correction that renders consistently in the tested environments.

## 2. Implemented

Changed the simulation seed in the article from 2025 to 2026. Seed 2025 failed the article health assertion on GitHub Ubuntu R 4.6.2 and passed narrowly on Totoro Linux R 4.6.1. Seed 2026 passed on Mac R 4.6.0 and Totoro Linux R 4.6.1. The tighter-optimizer experiment was rejected: it reduced the gradient but caused the Hessian-health assertion to warn.

**Mathematical contract:** No public R API, likelihood, formula grammar, family, or fitted model changed. The statistical model and article health thresholds are unchanged.

## 3a. Decisions and Rejected Alternatives

Decision: change the seed while preserving the example model and its health thresholds. The seed-2026 candidate reduced the maximum gradient from 0.009856 to 0.002013 on Totoro R 4.6.1 and passed the same core checks on Mac R 4.6.0. Rejected alternative: tightening optimizer tolerance, because the scratch run then warned on the Hessian-health check.

Assumptions made without asking: the article should retain its existing fit and health contract, and only the stochastic example seed should change. If the maintainer wants seed 2025 retained for comparison, keep the fix unmerged and document the platform-sensitive example instead.

## 4. Files Touched

- `vignettes/articles/behavioural-syndromes.Rmd`: changed one example seed.
- `docs/dev-log/check-log.d/2026-12-01-pkgdown-behavioural-syndromes-seed.md`: recorded commands and results.
- `docs/dev-log/after-task/2026-12-01-behavioural-syndromes-pkgdown-seed.md`: this report.

No `R/`, `src/`, tests, generated help files, design documents, NEWS, README, or navigation files changed.

## 5. Checks Run

- GitHub current-main pkgdown run `46542015361` on source `7b6ecf7fa1e68b95774ea7af92f5ec364e44a38a`, Ubuntu 26.04.1 / R 4.6.2: failed `isTRUE(fit_long$fit_health$converged)` in the article health section.
- Exact article render on the candidate, Mac R 4.6.0 / pkgdown 2.2.0 / rmarkdown 2.31: exit 0; maximum gradient 0.001477. Log: `/Users/z3437171/.codex/evidence/psi-followup-20261201/gllvmTMB-pkgdown-candidate-local-R460/run.log`.
- Exact article render from the candidate Rmd bytes, SHA-256 `da6bf0e19b70798edabe912347fdadbc8f4578421c88a98fdff0cb59bf57c2cb`, on Totoro Linux R 4.6.1 / pkgdown 2.2.0 / rmarkdown 2.31 / Pandoc 3.13: exit 0; maximum gradient 0.002013. Log: `/Users/z3437171/.codex/evidence/psi-followup-20261201/gllvmTMB-pkgdown-totoro-R461-20261201/candidate-run.log`.
- `Rscript --vanilla -e 'pkgdown::check_pkgdown()'` on the candidate, Mac R 4.6.0: exit 0, “No problems found.”
- `OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 Rscript tools/build-pkgdown.R`: interrupted after 9 minutes while rendering `man/extract_communality.Rd`; exit 1 is not a completed site result. Log: `/Users/z3437171/.codex/evidence/psi-followup-20261201/gllvmTMB-pkgdown-candidate-local-R460/full-site-build.log`.
- `git diff --check`: exit 0.
- `python3 /Users/z3437171/shinichi-brain/tools/slop_check.py /private/tmp/psi-tmb-main-PJ9vU8/gllvmTMB/docs/dev-log/after-task/2026-12-01-behavioural-syndromes-pkgdown-seed.md`: 0 findings.
- `Rscript --vanilla /Users/z3437171/shinichi-brain/tools/check-after-task.R /private/tmp/psi-tmb-main-PJ9vU8/gllvmTMB/docs/dev-log/after-task/2026-12-01-behavioural-syndromes-pkgdown-seed.md`: required structure passed; the global acceptance-ledger gate then stopped on three unrelated unmet ledgers: `.unlazy/ijsdm-response-information-forensics/GATES.md`, `.unlazy/ijsdm-response-information-GATES.md`, and `.unlazy/temporal-ar1/GATES.md`.

## 6. Tests of the Tests

The original seed failed on the exact-main Ubuntu R 4.6.2 pkgdown run. The candidate seed was tested by rendering the affected article on two different R versions and operating systems. The exact R 4.6.2 candidate run is still required; no test result is inferred from the seed-2025 baseline or the two local passes.

## 7. Roadmap Tick

N/A. The example remains in the existing behavioural-syndromes article and no capability or roadmap status changed.

## 7a. Issue Ledger

Inspected open issue [#347](https://github.com/itchyshin/gllvmTMB/issues/347), which tracks the behavioural-syndromes article in the public learning path. No issue comment or status change was made, and no new issue was created.

## 8. Consistency Audit

- `rg "\\bS_B\\b|\\bS_W\\b|\\\\bf S" .`: 343 repository matches, primarily historical records; the changed article has no match.
- `rg -n "gllvmTMB\\(" R vignettes README.md NEWS.md docs/design`: 1,004 call-site lines. In the changed article, the long-format call explicitly supplies `trait = "trait"`; the wide-format call uses `traits(...)` and omits `trait` correctly. No call syntax changed.
- `rg "in prep|in preparation" docs vignettes`: 109 repository matches; none in the changed article.
- `rg "\\bphylo\\(|\\bgr\\(|\\bmeta\\(|block_V\\(|phylo_rr\\(" vignettes`: 3 unrelated matches; none in the changed article.
- `rg "meta_known_V" README.md NEWS.md docs vignettes`: 391 historical/other-document matches; none in the changed article.
- `rg "gllvmTMB_wide" README.md NEWS.md docs vignettes`: 619 historical/other-document matches; none in the changed article.
- Scoped changed-article searches for legacy notation, deprecated aliases, `meta_known_V`, `gllvmTMB_wide`, and “in prep” returned no matches.

## 9. What Did Not Go Smoothly

The current-main failure did not reproduce on the first Mac run. Linux R 4.6.1 showed the seed-2025 gradient just below its threshold, while the stricter optimizer tolerance changed the Hessian diagnostic. A full site build spent more than 9 minutes in an unrelated reference example and was stopped to keep this follow-up bounded. The repository Graft index could not be queried because the installed tree-sitter module failed its code-signature check; targeted file reads and searches were used instead.

## 10. Known Residuals

The exact GitHub R 4.6.2 image has not yet tested the candidate, and the full-site build is incomplete. Keep the change unmerged until the exact-head pkgdown check passes and the review gate is satisfied. No release or tag is part of this follow-up.

## 11. Team Learning

Grace’s reproducibility perspective identified the runtime difference: the same fixed seed is not safely inside the health threshold across R versions, so the exact article must be checked on multiple environments and again on the CI runtime. Rose’s consistency perspective kept the fix limited to the example seed and recorded the incomplete full-site run rather than presenting it as a pass. The routed project manifest was missing for this disposable clone, and the Graft native module could not be loaded because of its code-signature mismatch. The Golden Set was not run because this slice changed no model code or shared failure class.

## 12. Cross-Product Coverage

This documentation-only seed change covers the affected article’s long- and wide-format example on Mac R 4.6.0 and Linux R 4.6.1. It does NOT cover the full pkgdown site, the exact GitHub R 4.6.2 image, other article examples, package-wide behavior, or model recovery and uncertainty. No estimator, family, API, or likelihood surface changed.
