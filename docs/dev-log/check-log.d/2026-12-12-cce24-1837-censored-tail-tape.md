# Check log for #1837

TMB fixed the upper-tail summation length using the rate at tape creation. Evaluating that tape at a higher rate could then truncate material probability. In the upper-tail branch the rate is below the censoring limit, so the limit bounds the intended term budget. Use that data value, apply the existing cap before integer conversion, and add count offsets after converting to the numeric type.

Parent head `d58bf11ab785d17d6ee47a0c702265faa9ee519d`. The installed parent had 99 passes and two failures. At C = 1000 a tape built at mean 1 returned negative log likelihood 81.1186 at mean 880, versus 81.1157 from R, and its score also differed. The installed patch gave 101 passes and no failures, errors, skips or warnings. The pinned Julia likelihood and score checks at the same case differed from the R oracles by 0 and 6.86e-11 respectively.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(1748-censored-poisson-tail|censored-poisson)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

R 4.6.0 and TMB 1.9.21. Scope scan `rg -n 'gll_log_pois_survival|hard cap|1837' src/gllvmTMB.cpp tests/testthat/test-1748-censored-poisson-tail.R`. Package-wide checks and cross-platform CI are pending.
