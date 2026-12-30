suppressMessages(library(TMB))
source("../rank2-poisson-functions.R")
dyn.load(dynlib("nested_pois2"))
sim <- function(n, p, seed = 1) {
  set.seed(seed)
  beta <- log(3) + runif(p, -0.2, 0.2)
  Lam <- cbind(runif(p, 0.4, 0.8), runif(p, 0.4, 0.8) * sample(c(-1, 1), p, TRUE))
  Lam[1, 2] <- 0
  sd <- runif(p, 0.3, 0.6)
  Z <- matrix(rnorm(n * 2), n, 2)
  eta <- matrix(beta, n, p, byrow = TRUE) + Z %*% t(Lam) +
    matrix(rnorm(n * p), n, p) %*% diag(sd)
  list(Y = matrix(rpois(n * p, exp(eta)), n, p), beta = beta, Lam = Lam, sd = sd)
}
pack <- function(beta, Lam, sd) c(beta, Lam[, 1], Lam[-1, 2], sd)
unpack <- function(par, p) list(beta = par[1:p],
  Lam = cbind(par[p + 1:p], c(0, par[2 * p + 1:(p - 1)])), sd = par[3 * p - 1 + 1:p])
Rnested <- function(par, Y, ko, ki) { u <- unpack(par, ncol(Y)); nested(Y, u$beta, u$Lam, u$sd, ko, ki)$loglik }
cdgrad <- function(f, par, h = 1e-5) vapply(seq_along(par), function(k) {
  e <- numeric(length(par)); e[k] <- h
  d1 <- (f(par + e) - f(par - e)) / (2 * h)
  d2 <- (f(par + 2 * e) - f(par - 2 * e)) / (4 * h)
  (4 * d1 - d2) / 3     # Richardson
}, 0)
mk <- function(Y, ko, ki, m_out, m_in, z0, par) {
  p <- ncol(Y); ro <- gh(ko); ri <- gh(ki); u <- unpack(par, p)
  MakeADFun(data = list(Y = Y, zo = ro$z, lwo = ro$logw, zi = ri$z, lwi = ri$logw,
                        z0 = z0, m_out = as.integer(m_out), m_in = as.integer(m_in)),
            parameters = list(beta = u$beta, lamfree = par[p + 1:(2 * p - 1)], sd = u$sd),
            DLL = "nested_pois2", random = NULL, silent = TRUE)
}
