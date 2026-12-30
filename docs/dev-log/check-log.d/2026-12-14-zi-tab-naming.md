# Prefer zi_tab for zero-inflated tail-adjusted beta

## Goal

Use the existing zero-inflated naming pattern and preserve scripts that
call `zitab()`. Guide readers from the family chooser and the diagnostics
article to the percentage-cover walkthrough.

## Checks

```sh
OPENBLAS_NUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(compile=FALSE,quiet=TRUE); testthat::test_file("tests/testthat/test-tab-family.R",stop_on_failure=TRUE,reporter="summary")'
rg -n 'zitab\(' README.md NEWS.md R/tab-family.R man/tab.Rd vignettes
bash tools/check-reader-surface.sh
git diff --check
```

The cover tests passed 33 assertions, including identical constructor
functions and matching runtime IDs, fitted parameters and log likelihoods.
The spelling scan found `zitab()` only in compatibility documentation.
The reader-surface check and whitespace check passed. The focused run
used the compiled DLL from the same C++ source.

The pkgdown check and the `percentage-cover`, `response-families`,
and `fit-diagnostics` article renders passed. Both guides contained
links to the rendered cover tutorial. An outside-checkout package check
with `--no-manual --ignore-vignettes` finished with zero errors, zero
warnings, and the existing note about an unqualified `tail()` call.
The suite reported 24,616 passing assertions and zero failures.
The affected articles were rendered separately.

## Claim boundary

FAM-COVER-TAB and FAM-COVER-ZITAB retain their partial validation scope.
The alias fits the same model. Mixed-trait ZITAB recovery was outside
this naming change.
