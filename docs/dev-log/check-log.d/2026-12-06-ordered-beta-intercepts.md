# Check-log for `jonly_ordered_beta`

Julia 1.12.7 on Totoro used GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898`. The 32-cell matrix yielded cutpoints `(-1.8171589226260252, 1.8174000127082317)`, precision `13.894252581150067` and log likelihood `-11.560623228345099`.

```sh
Rscript --vanilla -e 'source("R/ordered-beta-intercepts.R"); testthat::test_file("tests/testthat/test-ordered-beta-intercepts.R", reporter = "summary", stop_on_failure = TRUE)'
```

All 17 focused assertions passed. They cover fixed-parameter masses and density, score derivatives, fitted parameters, held-out placeholders and recovery on simulated data.

The boundary test found that Julia reports convergence when every interior mean is clipped. The corrected R fit returns a finite log likelihood and `converged = FALSE` on this fixture.

The same 17 assertions passed with `devtools::test()`. Roxygen generated no tracked changes and the pkgdown check found no problems. Scoped `R CMD check` (`--no-manual --no-examples --no-tests --ignore-vignettes`) returned 0 errors and 0 warnings, with the existing `TMB:::EvalADFunObject` note. Suggested package `psych` was unavailable locally.

Draft CI found five abort messages missing a corrective action. Adding that guidance restores the package-wide count from 775 to 770 with the existing ratchet. The 17 ordered-beta assertions passed again.
