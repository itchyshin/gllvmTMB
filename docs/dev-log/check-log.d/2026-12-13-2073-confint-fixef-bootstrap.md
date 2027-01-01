# Check-log: confint fixed-effect bootstrap refusal (#2073)

**Goal:** Confirm `confint(method = "bootstrap")` on fixed effects and on a direct variance parameter stops, and that the Wald matrix for the same fit is unchanged.

**Commands:**

    Rscript --vanilla -e 'testthat::test_local(".", filter = "issue-2073-confint-bootstrap")'
    Rscript --vanilla -e 'testthat::test_local(".", filter = "^confint-bootstrap$")'
    Rscript --vanilla -e 'source("dev/gapclose/count-bare-aborts.R"); hits <- count_bare_aborts("R"); cat(length(hits), "\n")'
    bash tools/check-reader-surface.sh

R 4.6.2. `testthat::test_local()` loads the package with `pkgload` and compiles `src/`.

**Results:**

- `test-issue-2073-confint-bootstrap.R`: FAIL 0 / WARN 0 / SKIP 0 / PASS 38
- `test-confint-bootstrap.R`: FAIL 0 / WARN 0 / SKIP 7 / PASS 0 (`GLLVMTMB_HEAVY_TESTS` unset; those tests are the Sigma bootstrap)
- bare-abort count: 770 (the ratchet ceiling; the new abort has a `>` next step)
- `tools/check-reader-surface.sh`: PASS

**Not run:** full `devtools::test()`, `devtools::check()`, pkgdown, three-OS CI. Sigma bootstrap refits were not run.

**Claim boundary:** The refusal is what these tests show. They do not show a parametric bootstrap for fixed effects, and they do not change any validation-debt row. Covariance-matrix bootstrap was not re-measured.

Stale-wording scan:

    rg -n 'Bootstrap on fixed effects is not implemented' R tests man NEWS.md
