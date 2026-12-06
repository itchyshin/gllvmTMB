# Check-log for `jonly_compoisson`

The Julia reference ran on Totoro with Julia 1.12.7 and GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898`. The underdispersed fixture compared two intercepts, one estimated exponent and the fitted likelihood. Tests also compare five normalizing constants, including the large-mode branch.

```sh
Rscript --vanilla -e 'source("R/compoisson-intercepts.R"); testthat::test_file("tests/testthat/test-compoisson-intercepts.R", reporter = "summary", stop_on_failure = TRUE)'
```

All 21 focused assertions passed. The optimizer stop flag was necessary alongside the independent gradient certification. The tests include an overdispersed simulation and a masked-placeholder control.

The boundary regression was first observed in independent review. Julia reported `converged = true` at `nu = 2.86e-8` with a natural-scale loss derivative of `+32.17894`. The R guard refuses to certify that boundary.

The 21 focused assertions also passed under `devtools::test()`. The package reference check found no problems. The scoped package check (`--no-manual --no-examples --no-tests --ignore-vignettes`) returned 0 errors and 0 warnings, with the existing `TMB:::EvalADFunObject` note and an informational message that suggested package `psych` was unavailable locally.

Five validation messages now give a corrective action. The package-wide bare-abort count returns to 770 without a change to the ratchet, and all 21 COM-Poisson assertions passed again.
