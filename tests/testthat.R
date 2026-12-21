options(Matrix.warnDeprecatedCoerce = 2)

library(testthat)
library(gllvmTMB)

# Repository CI shards the full suite across parallel jobs via
# GLLVMTMB_TEST_SHARD ("k/N"); unset means run everything, so a local
# devtools::test() is unchanged. The helper lives under testthat/ so R CMD check
# does not execute it as a test file in its own right, and is sourced here
# because the filter has to exist BEFORE test_check() is called.
#
# This is orthogonal to the GLLVMTMB_HEAVY_TESTS gate in testthat/setup.R:
# that decides WHICH tests run at all, this splits whatever is left across jobs.
source(file.path("testthat", "helper-shard-util.R"), local = TRUE)
gllvm_shard <- gllvm_shard_filter()

progress_log <- Sys.getenv("GLLVMTMB_COVERAGE_PROGRESS")
reporter <- getOption("testthat.default_check_reporter", "Check")
if (nzchar(progress_log)) {
  record_progress <- function(event, filename) {
    cat(format(Sys.time(), tz = "UTC", usetz = TRUE), event, basename(filename),
        "\n", file = progress_log, append = TRUE)
  }
  reporter <- R6::R6Class(
    "CoverageCheckReporter",
    inherit = testthat::CheckReporter,
    private = list(current_file = NULL),
    public = list(
      start_file = function(filename) {
        private$current_file <- filename
        record_progress("START", filename)
        super$start_file(filename)
      },
      end_file = function() {
        super$end_file()
        record_progress("END", private$current_file)
      }
    )
  )$new()
}

if (is.null(gllvm_shard)) {
  test_check("gllvmTMB", reporter = reporter)
} else {
  test_check("gllvmTMB", reporter = reporter, filter = gllvm_shard)
}
