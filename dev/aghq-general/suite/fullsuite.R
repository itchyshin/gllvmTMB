# fullsuite.R <version> <cores> [content filter]: every test file in its own single-thread process, 20 minutes each at most.
a <- commandArgs(TRUE); v <- a[1]; Sys.setenv(NOT_CRAN = "true"); base <- path.expand("~/aghq-general-smoke")
setwd(file.path(base, paste0("pkg", v), "tests/testthat")); out <- file.path(base, paste0("suite", v)); dir.create(out, showWarnings = FALSE)
f <- list.files(pattern = "^test-.*[.]R$"); if (length(a) > 2) f <- f[vapply(f, function(x) any(grepl(a[3], c(x, readLines(x, warn = FALSE)))), NA)]
f <- f[order(-file.size(f))]; cat(length(f), "files\n")
r <- parallel::mclapply(f, function(x) { t0 <- proc.time()[[3]]; log <- file.path(out, paste0(x, ".log"))
  code <- sprintf('library(gllvmTMB); r <- as.data.frame(testthat::test_file("%s", reporter = "check", stop_on_failure = FALSE, env = testthat::test_env("gllvmTMB"), package = "gllvmTMB", load_package = "installed")); cat("\\nRESULT %s", nrow(r), sum(r$passed), sum(r$failed), sum(r$error), sum(r$skipped), "\\n")', x, x)
  system2("timeout", c("1200", "Rscript", "-e", shQuote(code)), stdout = log, stderr = log); proc.time()[[3]] - t0 }, mc.cores = as.integer(a[2]), mc.preschedule = FALSE)
R <- do.call(rbind, lapply(seq_along(f), function(i) { l <- readLines(file.path(out, paste0(f[i], ".log")), warn = FALSE); g <- grep("RESULT test-", l, value = TRUE)
  n <- if (length(g)) as.numeric(strsplit(sub("^.*RESULT [^ ]+ ", "", g[length(g)]), " +")[[1]][1:5]) else rep(NA, 5)
  data.frame(file = f[i], tests = n[1], passed = n[2], failed = n[3], errors = n[4], skipped = n[5], sec = round(as.numeric(r[[i]]))) }))
write.csv(R, file.path(base, paste0("suite", v, ".csv")), row.names = FALSE)
cat("files", nrow(R), "finished", sum(!is.na(R$tests)), "passed", sum(R$passed, na.rm = TRUE), "failed", sum(R$failed, na.rm = TRUE), "errors", sum(R$errors, na.rm = TRUE), "skipped", sum(R$skipped, na.rm = TRUE), "\n")
print(R[is.na(R$tests) | R$failed > 0 | R$errors > 0, ], row.names = FALSE)
