# Check-log for `jonly_gp1`

Julia 1.12.7 on Totoro ran GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898`. Its default search uses absolute tolerance `1e-3`. At the returned dispersion, the R and Julia objectives agree. With absolute tolerance `1e-10` for the independent Julia profile, R and Julia also agree on fitted dispersion and likelihood for both signs.

```sh
Rscript --vanilla -e 'source("R/gp1-intercepts.R"); testthat::test_file("tests/testthat/test-gp1-intercepts.R", reporter = "summary", stop_on_failure = TRUE)'
```

All 27 focused assertions passed, including the large-count log mass and the raw negative-dispersion mass sum.

All 27 assertions also passed with `devtools::test()`. Roxygen generated no tracked changes and pkgdown found no problems. Scoped `R CMD check` (`--no-manual --no-examples --no-tests --ignore-vignettes`) returned 0 errors and 0 warnings, with the existing `TMB:::EvalADFunObject` note. Suggested package `psych` was unavailable locally.

Draft CI found three abort messages missing a corrective action. Adding that guidance restores the package-wide count from 773 to 770 with the existing ratchet. The 27 GP-1 assertions passed again.
