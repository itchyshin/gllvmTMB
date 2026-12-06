# Check-log for `jonly_felsenstein`

The internal R helper computes the Felsenstein contrasts for a bifurcating ape tree. The fixture uses the same node IDs and edge lengths as the reference, GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898` on Totoro with Julia 1.12.7.

```sh
Rscript --vanilla -e 'source("R/phylo-tree-precision.R"); source("R/felsenstein-contrasts.R"); testthat::test_file("tests/testthat/test-felsenstein-contrasts.R", reporter = "summary", stop_on_failure = TRUE)'
```

The 17 assertions passed with source loading and again with the locally installed `0.9.1` candidate. The first test failed when the helper was absent. An intentional contrast sign reversal failed the numerical comparison. An independent review repeated the focused test and checked the tree-ordering convention. `devtools::document()` generated no tracked changes and `pkgdown::check_pkgdown()` found no problems. The export is a separate API decision.

`devtools::check(args = "--no-manual")` installed the package and passed the standard and `donttest` examples. It reached the full suite, which was still running the early AGHQ tests at the local check time limit. The check was stopped, so the full suite result is incomplete. `R CMD check` also noted the existing `TMB:::EvalADFunObject` use.

Three validation messages now give a corrective action. The package-wide bare-abort count returns to 770 without a change to the ratchet, and all 17 Felsenstein assertions passed again.
