## Scores W1 to W4 and, once hard.csv exists, H1 and H2 of PLAN.md. Usage: summarise.R <folder>
dir <- commandArgs(TRUE)[1L]; tol <- 1e-4; ids <- sprintf("s%d-r%03d", rep(1:6, each = 40), rep(1:40, 6))
get <- function(id, s) { f <- file.path(dir, sprintf("%s-%s.rds", id, s)); if (file.exists(f)) readRDS(f) }
A <- do.call(rbind, lapply(ids, function(id) { a <- get(id, "fit-current"); b <- get(id, "fit-wide"); s <- as.integer(substr(id, 2, 2))
  u <- names(a$par) == "theta_diag_B"
  if (is.null(a) || is.null(b)) return(data.frame(id = id, setting = s, gap9 = NA, gap15 = NA, conv_current = !is.null(a) && a$converged, conv_wide = !is.null(b) && b$converged,
    agree_current = NA, agree_wide = NA, ratio = NA, seconds = NA, zeros = NA, nodes = NA))
  data.frame(id = id, setting = s, gap9 = b$value9 - a$value9, gap15 = b$value15 - a$value15, conv_current = a$converged, conv_wide = b$converged,
    agree_current = a$agree, agree_wide = b$agree, ratio = b$seconds / a$seconds, seconds = a$seconds, zeros = sum(a$par[u] < 1e-4), nodes = a$value9 - a$value15) }))
R <- do.call(rbind, lapply(ids, function(id) { a <- get(id, "fit-current"); r <- get(id, "restart")
  if (is.null(a) || is.null(r)) return(data.frame(id = id, start = 1:3, plain = NA, current = NA, wide = NA, smallest = NA))
  r[c("plain", "current", "wide")] <- r[c("plain", "current", "wide")] - a$value9; cbind(id = id, r) }))
K <- do.call(rbind, lapply(ids, function(id) { a <- get(id, "fit-current"); r <- get(id, "stuck"); if (is.null(r) || is.null(a)) return(NULL)
  r[c("plain", "current", "wide")] <- r[c("plain", "current", "wide")] - a$value9; cbind(id = id, r) }))
write.csv(A, file.path(dir, "fits.csv"), row.names = FALSE); write.csv(R, file.path(dir, "restarts.csv"), row.names = FALSE); write.csv(K, file.path(dir, "direct.csv"), row.names = FALSE)
st <- read.csv(file.path(dir, "status.csv")); say <- function(rule, ok, ...) cat(rule, if (isTRUE(ok)) "MET" else "NOT MET", ...,"\n")
miss <- function(v) is.na(v) | abs(v) > tol; excused <- A$agree_current[match(R$id, A$id)] %in% FALSE
bad <- function(step) sum(st$exit[st$step == step] != 0); cat("steps", nrow(st), "exit codes:"); print(table(st$step, st$exit))
say("W1", all(!is.na(A$gap9) & A$gap9 <= tol), "largest worsening", max(A$gap9), "largest improvement", -min(A$gap9), "fits that differ at all", sum(A$gap9 != 0, na.rm = TRUE))
say("W2", !any(miss(R$wide) & !excused), "misses of", nrow(R), ": plain", sum(miss(R$plain)), "current", sum(miss(R$current)), "wide", sum(miss(R$wide)), "wide and excused", sum(miss(R$wide) & excused), "better", sum(R$wide < -tol, na.rm = TRUE))
say("W3", bad("fit-wide") <= bad("fit-current") && sum(!A$conv_wide) <= sum(!A$conv_current), "unconverged current", sum(!A$conv_current), "wide", sum(!A$conv_wide))
say("W4", median(A$ratio) <= 1.5, "median time ratio", signif(median(A$ratio), 3), "range", signif(range(A$ratio), 3), "total hours", round(sum(A$seconds) / 3600, 1), round(sum(A$seconds * A$ratio) / 3600, 1))
cat("largest gap at 15 nodes", max(abs(A$gap15)), " 9 against 15 nodes: largest", max(abs(A$nodes)), "over 0.01:", sum(abs(A$nodes) > 0.01), "\n")
print(R[miss(R$current) | miss(R$wide), ]); print(A[A$gap9 != 0 | !A$conv_current | !A$conv_wide, ])
print(aggregate(cbind(agree_current = agree_current %in% TRUE, agree_wide = agree_wide %in% TRUE, conv_current, conv_wide) ~ setting, A, sum))
print(aggregate(cbind(seconds, zeros) ~ setting, A, median)); cat("direct test: rows", nrow(K), "misses current", sum(miss(K$current)), "wide", sum(miss(K$wide)), "\n")
f <- file.path(dir, "hard.csv")
if (file.exists(f)) { H <- read.csv(f); H$current <- ifelse(H$smallest < 1e-4, pmin(H$plain, H$lifted, na.rm = TRUE), H$plain); H$wide <- ifelse(H$smallest < 0.01, pmin(H$plain, H$lifted, na.rm = TRUE), H$plain)
  say("H1", nrow(H) == 1440L && !any(miss(H$wide)), "starts", nrow(H), "misses: plain", sum(miss(H$plain)), "wide", sum(miss(H$wide)))
  say("H2", sum(miss(H$current)) >= 5, "current", sum(miss(H$current)), "better than the fit", sum(H$wide < -tol, na.rm = TRUE)); print(H[miss(H$current) | miss(H$wide), ])
  cat("smallest SD at the end of plain starts:\n"); print(table(cut(H$smallest, c(0, 1e-4, 1e-3, 0.01, 0.05, 1)))) }
