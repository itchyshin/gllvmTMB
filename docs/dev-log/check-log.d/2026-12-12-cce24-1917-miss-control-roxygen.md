# Check log for the miss_control documentation block

The new private error helper split the `miss_control()` Roxygen block. Roxygen attached the description and argument documentation to the helper and left only export and examples on `miss_control()`. Move the helper ahead of the complete block.

On parent `5363cb77bee0cc978703dc239c1407c781a6ef6d`, `roxygen2::parse_file()` found one helper block and six missing tag groups on `miss_control()`. The patched parse finds zero helper blocks and one complete `miss_control()` block, including all three parameters. The checked help page already has these sections.

The installed candidate passed 241 assertions in three complete files with no failures, errors, skips or test warnings. The help-file and pkgdown checks passed. Pandoc reported its `--mathml` deprecation during the documentation check.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(miss-control|missing-response|column-coef-foundation)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
Rscript --vanilla -e 'tools::checkRd("man/miss_control.Rd"); pkgdown::check_pkgdown()'
git diff --check
```

Roxygen2 8.0.0 parsed both definitions. Scope scan `rg -n "Missing-data control|assert_miss_control|miss_control <- function" R/gllvmTMB.R`. Cross-platform CI is pending.
