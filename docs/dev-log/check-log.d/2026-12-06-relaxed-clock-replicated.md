# Check-log for `jonly_relaxed_clock`

The reference ran on Totoro with Julia 1.12.7 and GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898`. Pinned, free and boundary fixtures compare rates, iteration counts, objective trace and checked posterior states. The R recovery simulation used independent Brownian increments and Gaussian measurement noise.

```sh
Rscript --vanilla -e 'source("R/phylo-tree-precision.R"); source("R/relaxed-clock-replicated.R"); testthat::test_file("tests/testthat/test-relaxed-clock-replicated.R", reporter = "summary", stop_on_failure = TRUE)'
```

All 40 focused assertions passed. The pinned-variance reference stopped after 76 iterations. The free-prior interior fixture stopped after 166 iterations with prior variance `0.7849109793596003`.

The short-branch, zero-data regression failed before adding the zero-scale veto. Julia reported convergence in two iterations with rates near `0.001`; the R fit keeps the diagnostics and leaves convergence false.

All 40 assertions also passed with `devtools::test()`. Roxygen generated no tracked changes and pkgdown found no problems. Scoped `R CMD check` (`--no-manual --no-examples --no-tests --ignore-vignettes`) returned 0 errors and 0 warnings, with the existing `TMB:::EvalADFunObject` note. Suggested package `psych` was unavailable locally.

Seven validation messages now give a corrective action. The package-wide bare-abort count returns to 770 without a change to the ratchet, and all 40 relaxed-clock assertions passed again.
