## 2026-12-13 — refs #2046: `simulate()` stats-style `n=` partial match

Branch `cursor/1213w11-2046-simulate-n-partial` from `origin/main` @ `b5535dec7ef953398e950b232e961f876834186f`.

**Change:** `simulate.gllvmTMB_multi()` adds an `n` formal (default `NULL`) solely to preempt R partial matching of `n` to both `nsim` and `newdata`. A supplied `n` aborts with class `gllvmTMB_simulate_n_use_nsim` (or `gllvmTMB_simulate_n_nsim_conflict` when both `n` and `nsim` are set).

**Checks (local, `NOT_CRAN=true`, `OMP_NUM_THREADS=1`, `R_LIBS_USER=~/R/library`):**

```sh
Rscript --vanilla -e 'devtools::load_all(quiet=TRUE); testthat::test_file("tests/testthat/test-simulate-n-partial-2046.R", reporter="summary")'
```

Result: PASS 4 / FAIL 0 (single test, four expectations).

**Not run:** full `devtools::test()`; `pkgdown::check_pkgdown()`.

**Note:** open draft PR #2045 proposes an `n` → `nsim` alias instead; this slice keeps the documented `nsim` spelling only.