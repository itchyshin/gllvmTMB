# Quick PR tests: load the source package and run selected testthat files.
pkg <- commandArgs(trailingOnly = TRUE)[[1]]
mode <- Sys.getenv("CI_TEST_MODE", "full")
pkgload::load_all(".", quiet = TRUE, export_all = FALSE)

if (mode == "selected") {
  filter <- Sys.getenv("CI_TEST_FILTER", "")
  if (!nzchar(filter)) stop("Selected test filter is empty")
  results <- testthat::test_local(".", filter = filter, reporter = "summary")
} else if (mode == "full") {
  results <- testthat::test_local(".", reporter = "summary")
} else {
  stop("Unexpected CI test mode: ", mode)
}
df <- as.data.frame(results)
if (!nrow(df) || sum(df$passed, df$failed, df$error) == 0) {
  stop("The selected tests produced no test results")
}
if (sum(df$failed, df$error) > 0) stop("Package tests failed")
