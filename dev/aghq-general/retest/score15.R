## Scores V5 of PLAN.md. Usage: score15.R <folder> <replicates>
a <- commandArgs(TRUE); dir <- a[1L]; n <- as.integer(a[2L]); ids <- sprintf("s%d-r%03d", rep(1:6, each = n), rep(seq_len(n), 6)); tol <- 1e-4
Z <- read.csv(file.path(dir, "search15.csv")); Z <- Z[match(ids, Z$id), ]; F <- read.csv(file.path(dir, "fits.csv")); F <- F[F$engine == "new", ]; F <- F[match(ids, F$id), ]
gap <- Z$engine15 - Z$best15; raw <- Z$estimate15 - Z$best15; miss <- is.na(gap) | gap > tol; quiet <- miss & !(F$agree %in% FALSE)
cat("V5", if (!any(quiet)) "MET" else "NOT MET", "datasets", sum(!is.na(gap)), "of", length(ids), "; starts_agree TRUE", sum(F$agree %in% TRUE), "FALSE", sum(F$agree %in% FALSE), "NA", sum(is.na(F$agree)),
    "\nmisses with TRUE or NA:", sum(quiet), "; misses with FALSE:", sum(miss & !quiet), "\nlargest gap after refitting at 15 nodes:", max(gap, na.rm = TRUE), "; largest gap of the nine-node estimate itself:", max(raw, na.rm = TRUE), "; over 1e-4:", sum(raw > tol, na.rm = TRUE),
    "\nfailed reference starts:", sum(Z$failed_starts, na.rm = TRUE), "of", 20 * sum(!is.na(gap)), "\nseconds per dataset, median and largest:", median(Z$seconds, na.rm = TRUE), max(Z$seconds, na.rm = TRUE), "\n")
i <- which(miss | raw > tol | F$agree %in% FALSE); print(cbind(Z[i, ], gap = gap[i], raw = raw[i], agree = F$agree[i]), row.names = FALSE)
