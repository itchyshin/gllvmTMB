## G9. Binomial (10 trials, logit) through the kernel, judged from outside:
## (a) fixed-grid integration at ranks 1 and 2;
## (b) lme4::glmer(nAGQ = 25) at zero loadings, where the model splits into one
##     random-intercept model per trait with a level for every cell.
suppressMessages(devtools::load_all(file.path(dirname(sub("^--file=", "",
  grep("^--file=", commandArgs(FALSE), value = TRUE)[1L])), "..", ".."), quiet = TRUE))
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
h <- new.env(parent = asNamespace("gllvmTMB"))
source(file.path(here, "../../tests/testthat/helper-aghq-nested.R"), local = h)
.aghq_nested_central <- gllvmTMB:::.aghq_nested_central
bad <- 0L
say <- function(label, value, bound) {
  pass <- is.finite(value) && value < bound; if (!pass) bad <<- bad + 1L
  cat(sprintf("%-56s %.3e (< %.0e) %s\n", label, value, bound, if (pass) "ok" else "FAIL"))
}
for (d in 1:2) for (seed in 1:3) {
  m <- h$nested_panel(100 * d + seed, 6L, 5L, d, "binomial")
  say(sprintf("fixed grid, rank %d, seed %d", d, seed),
      abs(h$nested_problem(m, 15L)$evaluate(m$par)$value +
            h$nested_reference(m$Y, m$beta, m$Lam, m$sd, 10, "binomial")), 1e-6)
}
m <- h$nested_panel(7, 80L, 4L, 1L, "binomial")
P <- h$nested_problem(m, 25L)
sat <- 0; ref <- 0; est <- m$par; est[names(est) == "theta_rr_B"] <- 0
for (j in 1:4) {
  y <- m$Y[, j]; dat <- data.frame(y = y, f = 10 - y, cell = factor(seq_along(y)))
  g <- suppressMessages(lme4::glmer(cbind(y, f) ~ 1 + (1 | cell), dat, binomial(), nAGQ = 25L,
         control = lme4::glmerControl(optimizer = "bobyqa", tolPwrss = 1e-10)))
  ## With nAGQ > 1 glmer reports the log-likelihood relative to the saturated
  ## model, so that constant is added back.
  ref <- ref + as.numeric(logLik(g)) + sum(dbinom(y, 10, y / 10, log = TRUE))
  est[names(est) == "b_fix"][j] <- lme4::fixef(g)
  est[names(est) == "theta_diag_B"][j] <- lme4::getME(g, "theta")
}
say("glmer nAGQ = 25, log-likelihood at its own estimates", abs(-P$evaluate(est)$value - ref), 1e-4)
free <- names(est) != "theta_rr_B"
say("glmer estimates are stationary for the nested rule", max(abs(.aghq_nested_central(P, est)[free])), 2e-2)
cat(if (bad) "BINOMIAL FAIL\n" else "BINOMIAL PASS\n"); if (bad) quit(status = 1L)
