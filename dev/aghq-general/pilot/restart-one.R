## Report only: the one restart that missed gate G7E (setting 2, dataset 250, start 3). Second optimum, or stopped early?
## Usage: Rscript --vanilla dev/aghq-general/pilot/restart-one.R   (run from the repository, package loaded from source)
suppressMessages(devtools::load_all(".", quiet = TRUE)); options(digits = 6)
src <- readLines("dev/aghq-general/pilot/restart-lift.R"); from <- grep("^cells <- ", src); to <- grep("^one <- ", src)
eval(parse(text = src[from:(to - 1L)])); body1 <- src[to:(grep("^b <- read", src) - 1L)]
## The same data and starts as the study: rebuild `one` and stop before its last statement.
cut <- grep("do.call\\(rbind, lapply\\(1:3", body1); eval(parse(text = c(body1[seq_len(cut - 1L)], "  environment() }")))
every <- TRUE; e <- one(2L, 250L)
with(e, { for (i in 1:3) { s <- base; s[P$loading] <- rnorm(length(P$loading), 0, 0.6); s[P$diagonal] <- runif(length(P$diagonal), 0.1, 0.8) }
  o <- go(s); f <- fit$opt$objective; report <- function(label, par, value) cat(sprintf("%-34s worse by %.3g, largest slope %.3g, smallest SD %.3g\n", label, value - f,
    max(abs(gllvmTMB:::.aghq_nested_central(P, par))), min(par[P$diagonal])))
  report("restart as it stopped", o$par, o$value); cat(o$message, "\n")
  a <- go(o$par); report("continued from there", a$par, a$value)
  for (h in c(0.02, 0.1)) { set.seed(1); v <- vapply(1:5, function(j) go(pmax(o$par + rnorm(length(o$par), 0, h), ifelse(seq_along(o$par) %in% P$diagonal, 1e-3, -Inf)))$value - f, 1)
    cat("nudged by", h, ": worse by", signif(v, 3), "\n") }
  l <- o$par; l[P$diagonal] <- pmax(l[P$diagonal], 0.15); report("lifted, as a cut-off of 0.01 would", go(l)$par, go(l)$value)
  S <- function(t) { L <- matrix(0, P$n_traits, P$d); L[P$slot] <- t[P$loading]; tcrossprod(L) + diag(t[P$diagonal]^2) }
  cat("largest change in a variance or covariance", signif(max(abs(S(o$par) - S(base))), 3), "\n"); print(rbind(fit_sd = base[P$diagonal], restart_sd = o$par[P$diagonal])) })
