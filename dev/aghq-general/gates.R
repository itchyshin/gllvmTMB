## Acceptance checks for the ledger: Rscript --vanilla dev/aghq-general/gates.R G4
## Each prints its measured numbers, then "<id> MET" only if every bound holds.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
id <- commandArgs(TRUE)[1L]
csv <- function(f) read.csv(file.path(here, f))
run <- function(f) { x <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
  c("--vanilla", shQuote(file.path(here, f))), stdout = TRUE)); cat(tail(x, 20L), sep = "\n"); tail(x, 1L) }
testthat_ok <- function(filter) {
  Sys.setenv(NOT_CRAN = "true")
  suppressMessages(devtools::load_all(file.path(here, "..", ".."), quiet = TRUE))
  r <- as.data.frame(testthat::test_dir(file.path(here, "..", "..", "tests", "testthat"),
    filter = filter, reporter = "silent", stop_on_failure = FALSE,
    env = testthat::test_env("gllvmTMB"), load_package = "none"))
  cat("tests", nrow(r), "passed", sum(r$passed), "failed", sum(r$failed), "errors", sum(r$error),
      "skipped", sum(r$skipped), "\n")
  if (any(r$failed > 0 | r$error)) print(r[r$failed > 0 | r$error, c("file", "test")])
  nrow(r) > 0L && sum(r$passed) > 0L && !any(r$failed > 0 | r$error)
}
ok <- switch(id,
  G1 = { m <- max(abs(csv("tiny-fixtures.csv")$k15)); n <- nrow(csv("tiny-fixtures.csv"))
         cat("fixtures", n, "largest gap at 15 nodes", m, "\n"); n == 20L && m < 1e-6 },
  G2 = identical(run("engine-check.R"), "ENGINE PASS"),
  ## The kernels the package ships, plus the wider development table; both with broken controls.
  G3 = { a <- identical(run("package-kernels.R"), "PACKAGE KERNELS PASS"); identical(run("test-kernels.R"), "KERNELS PASS") && a },
  G4 = { b <- csv("gate-rerun.csv"); bad <- sum(!(abs(b$gap) <= 1e-3))
         print(summary(b$gap)); cat("panels", nrow(b), "outside 1e-3:", bad, "\n"); nrow(b) == 20L && bad <= 2L },
  G4P = { b <- csv("package-gate.csv"); for (k in c(9L, 15L)) { x <- b[b$k == k, ]
            cat("nodes", k, "panels", nrow(x), "AGHQ used", sum(x$used %in% TRUE), "converged", sum(x$converged %in% TRUE),
                "outside 1e-3:", sum(!(abs(x$gap) <= 1e-3)), "largest gap", max(abs(x$gap)), "\n") }
          all(table(b$k) == 20L) && all(b$used %in% TRUE) && all(tapply(!(abs(b$gap) <= 1e-3), b$k, sum) <= 2L) },
  G4B = { b <- csv("optimum-gate.csv"); s <- split(b, b$case)
            for (x in s) cat(x$family[1L], "rank", x$d[1L], "panels", nrow(x), "AGHQ used", sum(x$used %in% TRUE), "converged", sum(x$converged %in% TRUE),
                             "outside 1e-3:", sum(!(abs(x$gap) <= 1e-3)), "largest gap", max(abs(x$gap)),
                             "| of which distance to the optimum", max(x$short), "and integration error", max(abs(x$gap + x$short)),
                             "| start at the truth fell short on", sum(x$from_truth > 1e-3), "\n")
            length(s) == 4L && all(table(b$case) == 20L) && all(b$used %in% TRUE) && all(vapply(s, function(x) sum(!(abs(x$gap) <= 1e-3)), 1) <= 2) },
  G5 = { b <- csv("first-run/tiny-fits-results.csv"); m <- max(abs(b$ll11 - b$ll15))
         cat("largest change 11 to 15 nodes", m, "\n"); nrow(b) == 20L && m < 1e-3 },
  G6 = testthat_ok("^aghq-nested$"),
  G7 = { b <- csv("pilot/fixed-engine/restarts.csv"); stopifnot(c("alt1", "alt2", "alt3") %in% names(b)); v <- abs(as.matrix(b[c("alt1", "alt2", "alt3")]))
         ## Every restart must finish and land within 1e-4 of the fit, unless the fit says "multimodal".
         bad <- apply(v, 1L, function(x) anyNA(x) || any(x > 1e-4))
         cat("fits", nrow(b), "failed restarts", sum(is.na(v)), "fits with a restart over 1e-4 away or failed", sum(bad),
             "of those labelled", sum(bad & b$multimodal), "better optimum missed", sum(b$spread > 1e-4, na.rm = TRUE), "\n")
         nrow(b) >= 20L && all(!bad | b$multimodal) },
  ## Added after G7 failed and after restart-lift.csv showed why on 96 datasets; its rule was set before the run on all 450.
  ## It asks a different question (the engine's whole start routine, from 3 random starts) and does not replace G7.
  G7E = { b <- csv("pilot/fixed-engine/restart-all.csv"); bad <- !(abs(b$lifted) <= 1e-4)
          cat("restarts", nrow(b), "worse or failed", sum(is.na(b$lifted) | b$lifted > 1e-4), "better", sum(b$lifted < -1e-4, na.rm = TRUE),
              "of either, labelled", sum(bad & b$starts_agree %in% FALSE), "\n")
          nrow(b) == 1350L && all(!bad | b$starts_agree %in% FALSE) },
  G8 = testthat_ok("aghq"),
  G9 = identical(run("binomial-check.R"), "BINOMIAL PASS"),
  G11 = { f <- system2("git", c("-C", shQuote(file.path(here, "..", "..")), "diff", "--name-only", "af71e2f33"), stdout = TRUE)
          g <- grepl("^(src/|NEWS|README|vignettes/|docs/design/|man/|NAMESPACE|R/(z-)?confint|R/aghq-poisson-unique|R/aghq-psi-profile)", f)
          cat("files changed", length(f), "forbidden", sum(g), f[g], "\n")
          cat("interval files changed (refusal of nested fits, approved 21 Dec):", grep("^R/profile", f, value = TRUE), "\n"); length(f) > 0L && !any(g) },
  stop("unknown gate"))
if (!isTRUE(ok)) { cat(id, "NOT MET\n"); quit(status = 1L) }
cat(id, "MET\n")
