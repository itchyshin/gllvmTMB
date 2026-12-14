# Invoke with Rscript --vanilla recovery.R OUT.csv N START
# Each replicate has a fixed seed independent of batch size and partition.
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 3L)
output <- args[[1L]]
nrep <- as.integer(args[[2L]])
first <- as.integer(args[[3L]])
stopifnot(nrep > 0L, first >= 1L)
library(gllvmTMB)

scenarios <- data.frame(
  scenario = c("no_extra", "separable", "weak_separation"),
  mu = c(0.55, 0.55, 0.18),
  phi = c(6, 6, 3),
  pi = c(0, 0.24, 0.24)
)

run_one <- function(scenario, replicate) {
  set.seed(671000L + 10000L * scenario + replicate)
  n <- 300L
  delta <- 0.10
  design <- scenarios[scenario, ]
  shape1 <- design$mu * design$phi
  shape2 <- (1 - design$mu) * design$phi
  y <- rbeta(n, shape1, shape2)
  y[y < delta] <- 0
  y[y > 1 - delta] <- 1
  y[runif(n) < design$pi] <- 0
  dat <- data.frame(unit = factor(seq_len(n)), trait = factor("cover"), y)
  p0 <- design$pi + (1 - design$pi) * pbeta(delta, shape1, shape2)
  p1 <- (1 - design$pi) * pbeta(1 - delta, shape1, shape2, lower.tail = FALSE)
  recorded_mean <- p1 + (1 - design$pi) *
    integrate(function(x) x * dbeta(x, shape1, shape2), delta, 1 - delta)$value
  output <- data.frame(
    scenario = design$scenario, replicate, n, true_p0 = p0, true_p1 = p1,
    true_pi = design$pi, true_mean = recorded_mean, ok = FALSE,
    estimate_p0 = NA_real_, estimate_p1 = NA_real_, estimate_pi = NA_real_,
    estimate_mean = NA_real_, message = ""
  )
  warnings <- character()
  fit <- tryCatch(
    withCallingHandlers(
      suppressMessages(gllvmTMB(
        y ~ 1, data = dat, unit = "unit", trait = "trait", family = zitab(delta),
        control = gllvmTMBcontrol(se = FALSE)
      )),
      warning = function(w) {
        warnings <<- c(warnings, conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    ),
    error = identity
  )
  if (inherits(fit, "error")) {
    output$message <- conditionMessage(fit)
    return(output)
  }
  gradient <- max(abs(fit$tmb_obj$gr(fit$opt$par)))
  output$ok <- fit$opt$convergence == 0L && is.finite(gradient) && gradient <= 1e-3
  phi <- fit$report$phi_beta[1L]
  pi <- fit$report$zi[1L]
  eta <- fitted(fit, type = "link")$est[1L]
  a <- plogis(eta) * phi
  b <- plogis(-eta) * phi
  output$estimate_pi <- pi
  output$estimate_p0 <- pi + (1 - pi) * pbeta(delta, a, b)
  output$estimate_p1 <- (1 - pi) * pbeta(1 - delta, a, b, lower.tail = FALSE)
  output$estimate_mean <- fitted(fit)$est[1L]
  output$message <- paste(c(paste("optimizer", fit$opt$convergence, "gradient", gradient),
                            warnings), collapse = " | ")
  output
}

rows <- expand.grid(scenario = seq_len(nrow(scenarios)),
                    replicate = seq.int(first, length.out = nrep))
results <- lapply(seq_len(nrow(rows)), function(i) {
  run_one(rows$scenario[i], rows$replicate[i])
})
write.csv(do.call(rbind, results), output, row.names = FALSE)
