# Check-log: stabilize behavioural-syndromes article rendering

**Goal:** Reproduce the current-main pkgdown failure in `behavioural-syndromes.Rmd` and check a documentation-only seed adjustment across local and Linux R versions.

**Commands:**

    Rscript --vanilla -e 'pkgdown::build_article("articles/behavioural-syndromes", quiet = FALSE)'
    Rscript --vanilla -e 'pkgdown::check_pkgdown()'
    OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 Rscript tools/build-pkgdown.R
    rg "\\bS_B\\b|\\bS_W\\b|\\\\bf S" .
    rg -n "gllvmTMB\\(" R vignettes README.md NEWS.md docs/design
    rg "in prep|in preparation" docs vignettes
    rg "\\bphylo\\(|\\bgr\\(|\\bmeta\\(|block_V\\(|phylo_rr\\(" vignettes
    rg "meta_known_V" README.md NEWS.md docs vignettes
    rg "gllvmTMB_wide" README.md NEWS.md docs vignettes

**Results:** The original seed 2025 failed the GitHub Ubuntu R 4.6.2 article health assertion on current main `7b6ecf7fa1e68b95774ea7af92f5ec364e44a38a` (pkgdown run 46542015361). On Linux R 4.6.1, the same seed passed narrowly, with maximum gradient 0.009856 against the 0.01 threshold. Changing only the example seed to 2026 gave exit 0 on Mac R 4.6.0 and Totoro Linux R 4.6.1; maximum gradients were 0.001477 and 0.002013, respectively, and the core health checks passed. `pkgdown::check_pkgdown()` exited 0 with “No problems found.” The full-site script was stopped after 9 minutes while executing an unrelated `extract_communality()` example; its exit 1 is an interrupted build, not a site result. The global consistency scans found historical matches; scoped scans of the changed article found no legacy notation, deprecated alias, old function name, or in-preparation claim. Its long-format call has `trait = "trait"`; its wide-format call uses `traits(...)` and correctly has no `trait` argument. `git diff --check` passed.

Closeout: `slop_check.py` reported 0 findings. The after-task structure validator passed, then reported three unrelated unmet acceptance ledgers: `.unlazy/ijsdm-response-information-forensics/GATES.md`, `.unlazy/ijsdm-response-information-GATES.md`, and `.unlazy/temporal-ar1/GATES.md`.

**Not run:** Full `devtools::check()` and a complete site render. The changed example has not yet run on the exact GitHub R 4.6.2 image; the candidate must remain unmerged until that exact-head GitHub check reports the article result.

**Claim boundary:** This is a one-line example-seed change. It does not change model code, likelihoods, API, or validation-debt status, and the two successful local builds do not replace the pending R 4.6.2 GitHub check.
