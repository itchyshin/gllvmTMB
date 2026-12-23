## Scores the study by the rules in ../PLAN.md. Written before any result was read.
## Arg: folder with the .row.csv and .est.csv files, and the job list.
a <- commandArgs(TRUE); D <- a[1L]; jobs <- read.table(a[2L], col.names = c("n", "rep", "arm", "search"))
jobs$id <- sprintf("n%d-r%03d-%s", jobs$n, jobs$rep, jobs$arm); options(width = 200, digits = 4)
read <- function(kind) do.call(rbind, lapply(list.files(D, paste0("\\.", kind, "\\.csv$"), full.names = TRUE), read.csv))
R <- read("row"); E <- read("est"); stopifnot(!anyDuplicated(R$id), all(R$id %in% jobs$id))
R <- merge(jobs[c("id", "n", "rep", "arm", "search")], R[setdiff(names(R), c("n", "rep", "arm"))], all.x = TRUE)   # a job without a result is a failure
R$ok <- R$status %in% "ok" & R$converged %in% TRUE; R$err[!R$ok] <- Inf
interval <- function(x) mean(x) + c(0, -1, 1) * qt(.95, length(x) - 1) * sd(x) / sqrt(length(x))
E$mean_log <- E$b + E$v / 2
per <- function(n, arm, what) { ids <- sprintf("n%d-r%03d", n, 1:100); pick <- function(s) { x <- E[E$id %in% paste0(ids, "-", s), ]; x[order(x$id, x$trait), ] }
  f <- pick("full"); m <- pick(arm); key <- function(x) paste(sub("-[a-z0-9]+$", "", x$id), x$trait); both <- intersect(key(f), key(m))
  d <- m[match(both, key(m)), what] - f[match(both, key(f)), what]; tapply(d, sub(" .*", "", both), mean) }
out <- NULL
for (n in c(100, 300)) for (arm in c("r10", "r30", "dep")) { x <- R[R$n == n & R$arm == arm, ]; f <- R[R$n == n & R$arm == "full", ]
  i1 <- interval(per(n, arm, "b")); i2 <- interval(per(n, arm, "mean_log")); ratio <- median(x$err) / median(f$err); lim <- c(r10 = 1.25, r30 = 1.5, dep = 1.75)[[arm]]
  out <- rbind(out, data.frame(n, arm, b = i1[1], b_lo = i1[2], b_hi = i1[3], M1 = i1[2] > -.1 & i1[3] < .1, log_mean = i2[1], lo = i2[2], hi = i2[3], M2 = i2[2] > -.05 & i2[3] < .05,
    ratio, limit = lim, M3 = ratio <= lim, failed = sum(!x$ok), M4 = sum(!x$ok) <= 2, gaps = mean(x$missing, na.rm = TRUE), secs = median(x$secs, na.rm = TRUE), secs_full = median(f$secs, na.rm = TRUE))) }
print(out, row.names = FALSE)
s <- R[R$search == 1, ]; miss <- s$gap > 1e-4
cat("\nM5: searches", nrow(s), "finished", sum(!is.na(s$gap)), "; misses with starts_agree TRUE or unknown", sum(miss & !(s$agree %in% c("FALSE", FALSE)), na.rm = TRUE), "; with FALSE", sum(miss & s$agree %in% c("FALSE", FALSE), na.rm = TRUE),
  "; largest gap", max(s$gap, na.rm = TRUE), "; failed starts", sum(20 - s$n_ok, na.rm = TRUE), if (sum(miss & !(s$agree %in% c("FALSE", FALSE)), na.rm = TRUE) <= 4 && !anyNA(s$gap)) "; M5 MET\n" else "; M5 NOT MET\n")
cat("\nstarts_agree by arm\n"); print(table(R$arm, R$agree, R$n, useNA = "ifany")); cat("cautions:", sum(R$caution, na.rm = TRUE), "; largest node change:", max(abs(R$node_change), na.rm = TRUE), "\n")
cat("\nReported without a rule: every arm, median covariance error by AGHQ and Laplace, ratio to complete\n")
print(do.call(rbind, by(R, list(R$arm, R$n), function(x) { f <- R[R$n == x$n[1] & R$arm == "full" & R$rep %in% x$rep, ]; b <- per(x$n[1], x$arm[1], "b"); m <- per(x$n[1], x$arm[1], "mean_log")
  data.frame(n = x$n[1], arm = x$arm[1], fits = nrow(x), failed = sum(!x$ok), aghq = median(x$err), laplace = median(x$err_lap, na.rm = TRUE), ratio = median(x$err) / median(f$err), b = mean(b), log_mean = mean(m), min_shared = min(x$min_shared, na.rm = TRUE), min_nonzero = min(x$min_nonzero, na.rm = TRUE)) })), row.names = FALSE)
bad <- R[!R$ok | (!is.na(R$gap) & R$gap > 1e-4) | R$agree %in% c("FALSE", FALSE), c("id", "status", "converged", "agree", "spread", "gap", "node_change", "msg")]
cat("\nFailures, misses and disagreeing starts\n"); print(bad, row.names = FALSE)
