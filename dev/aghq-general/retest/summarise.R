## Scores V1 to V4 of PLAN.md. Usage: summarise.R <folder> <replicates>
a <- commandArgs(TRUE); dir <- a[1L]; tol <- 1e-4; ids <- sprintf("s%d-r%03d", rep(1:6, each = as.integer(a[2L])), rep(seq_len(as.integer(a[2L])), 6))
read <- function(e) do.call(rbind, lapply(ids, function(id) { f <- file.path(dir, sprintf("%s.%s.csv", id, e)); if (file.exists(f)) read.csv(f) else
  data.frame(id = id, engine = e, value9 = NA, value15 = NA, converged = FALSE, agree = NA, spread = NA, n_starts = NA, start_used = NA, seconds = NA) }))
O <- read("old"); N <- read("new"); Z <- read.csv(file.path(dir, "search.csv")); Z <- Z[match(ids, Z$id), ]; st <- read.csv(file.path(dir, "status.csv"))
write.csv(rbind(O, N), file.path(dir, "fits.csv"), row.names = FALSE)
cat("steps", nrow(st), "of", 2 * length(ids), "; exit codes\n"); print(table(st$engine, st$exit))
cat("largest R against Julia value difference", max(abs(c(Z$old9 - O$value9, Z$new9 - N$value9)), na.rm = TRUE), "\n")
say <- function(rule, ok, ...) cat(rule, if (isTRUE(ok)) "MET" else "NOT MET", ..., "\n")
gain <- function(X) X$value9 - Z$best9; better <- function(X) is.na(gain(X)) | gain(X) > tol; quiet <- function(X) better(X) & !(X$agree %in% FALSE)
say("V1", !any(quiet(N)), "new engine: better optimum exists", sum(better(N)), ", not labelled", sum(quiet(N)), "; old engine:", sum(better(O)), ",", sum(quiet(O)))
say("V2", all(!is.na(N$value9 - O$value9) & N$value9 - O$value9 <= tol), "largest worsening", max(N$value9 - O$value9, na.rm = TRUE), "; improved by over 1e-4:", sum(N$value9 - O$value9 < -tol, na.rm = TRUE))
bad <- function(e) sum(st$exit[st$engine == e] != 0); say("V3", bad("new") <= bad("old") && sum(!N$converged) <= sum(!O$converged), "errors or timeouts old", bad("old"), "new", bad("new"), "; unconverged old", sum(!O$converged), "new", sum(!N$converged))
r <- N$seconds / O$seconds; say("V4", median(r) <= 2, "median ratio", signif(median(r), 3), "middle 90%", signif(quantile(r, c(.05, .95), na.rm = TRUE), 3), "; median seconds", median(O$seconds, na.rm = TRUE), median(N$seconds, na.rm = TRUE))
cat("largest change at 15 nodes, new minus old:", range(N$value15 - O$value15, na.rm = TRUE), "; 9 against 15 nodes:", max(abs(N$value9 - N$value15), na.rm = TRUE), "\n")
s <- substr(ids, 1, 2); cat("starts_agree\n"); print(table(setting = s, old = O$agree, useNA = "ifany")); print(table(setting = s, new = N$agree, useNA = "ifany"))
print(cbind(id = ids, old_gain = gain(O), new_gain = gain(N), old_gain15 = O$value15 - Z$best15, new_gain15 = N$value15 - Z$best15, old_agree = O$agree, new_agree = N$agree, Z[c("n_best", "sigma_gap")])[better(O) | better(N) | N$agree %in% FALSE | O$agree %in% FALSE, ], row.names = FALSE)
w <- file.path(dir, "search-wide.csv")
if (file.exists(w)) { Z <- read.csv(w); Z <- Z[match(ids, Z$id), ]
  cat("wide search (no rule): better optimum than new", sum(better(N)), ", not labelled", sum(quiet(N)), "; than old", sum(better(O)), ",", sum(quiet(O)), "\n"); print(cbind(id = ids, new_gain = gain(N), agree = N$agree)[better(N), ]) }
