# Fixed-parameter panel for the nested AGHQ engine, and a reference integral
# that shares none of its code: fixed Gauss-Legendre grids, no modes, no
# Hermite nodes, base-R densities.
nested_panel <- function(seed, n, p, d, family = c("poisson", "binomial"),
                         sd = stats::runif(p, 0.2, 0.7)) {
  family <- match.arg(family)
  withr::local_seed(seed)
  Lam <- matrix(stats::runif(p * d, 0.2, 0.7) * sample(c(-1, 1), p * d, TRUE), p, d)
  Lam[upper.tri(Lam)] <- 0
  sd <- force(sd)
  beta <- stats::runif(p, -0.3, 1)
  eta <- rep(beta, each = n) + tcrossprod(matrix(stats::rnorm(n * d), n), Lam) +
    matrix(stats::rnorm(n * p), n) * rep(sd, each = n)
  size <- if (family == "poisson") 1 else 10
  y <- if (family == "poisson") stats::rpois(n * p, exp(eta)) else
    stats::rbinom(n * p, size, stats::plogis(eta))
  site <- rep(seq_len(n), p)
  trait <- rep(seq_len(p), each = n)
  shuffled <- sample(n * p)
  slot <- rbind(cbind(seq_len(d), seq_len(d)),
                which(row(Lam) > col(Lam), arr.ind = TRUE))
  par <- stats::setNames(c(beta, Lam[slot], sd),
    rep(c("b_fix", "theta_rr_B", "theta_diag_B"), c(p, nrow(slot), p)))
  list(Y = matrix(y, n), beta = beta, Lam = Lam, sd = sd, size = size, par = par,
       family = family,
       data = list(n_sites = n, n_traits = p, site_id = site[shuffled] - 1L,
                   trait_id = trait[shuffled] - 1L, y = y[shuffled],
                   n_trials = rep(size, n * p), offset_vec = numeric(n * p),
                   X_fix = (outer(trait, seq_len(p), `==`) + 0)[shuffled, ]))
}

nested_problem <- function(panel, k, d = ncol(panel$Lam)) {
  id <- if (panel$family == "poisson") 2L else 1L
  .aghq_nested_problem(panel$data, names(panel$par), d, k,
                       .aghq_nested_kernel_for(id, 0L))
}

nested_reference <- function(Y, beta, Lam, sd, size = 1, family = "poisson",
                             n_z = 81L, n_u = 121L) {
  legendre <- function(k, bound) {
    i <- seq_len(k - 1L)
    J <- matrix(0, k, k)
    J[cbind(i, i + 1L)] <- J[cbind(i + 1L, i)] <- i / sqrt(4 * i^2 - 1)
    e <- eigen(J, symmetric = TRUE)
    x <- bound * e$values
    list(x = x, logw = log(2 * bound * e$vectors[1L, ]^2) + stats::dnorm(x, log = TRUE))
  }
  log_sum <- function(M) {
    top <- apply(M, 1L, max)
    top + log(rowSums(exp(M - top)))
  }
  density <- function(y, eta) if (family == "poisson") {
    stats::dpois(y, exp(eta), log = TRUE)
  } else {
    stats::dbinom(y, size, stats::plogis(eta), log = TRUE)
  }
  d <- ncol(Lam)
  z <- legendre(n_z, 7)
  u <- legendre(n_u, 7.5)
  index <- as.matrix(expand.grid(rep(list(seq_len(n_z)), d)))
  Z <- matrix(z$x[index], ncol = d)
  logw <- rowSums(matrix(z$logw[index], ncol = d))
  keep <- rowSums(Z^2) < 49
  Z <- Z[keep, , drop = FALSE]
  sum(vapply(seq_len(nrow(Y)), function(i) {
    total <- logw[keep]
    for (j in which(!is.na(Y[i, ]))) {
      eta <- outer(beta[j] + drop(Z %*% Lam[j, ]), sd[j] * u$x, `+`)
      total <- total + log_sum(matrix(density(Y[i, j], eta), nrow(eta)) +
                                 rep(u$logw, each = nrow(eta)))
    }
    max(total) + log(sum(exp(total - max(total))))
  }, numeric(1L)))
}

# The same panel with the cells in `gone` (site by trait, logical) not observed.
nested_without <- function(panel, gone) {
  keep <- !gone[cbind(panel$data$site_id, panel$data$trait_id) + 1L]
  for (name in c("site_id", "trait_id", "y", "n_trials", "offset_vec")) {
    panel$data[[name]] <- panel$data[[name]][keep]
  }
  panel$data$X_fix <- panel$data$X_fix[keep, , drop = FALSE]
  panel$Y[gone] <- NA
  panel
}

nested_long <- function(panel) {
  n <- nrow(panel$Y)
  p <- ncol(panel$Y)
  data.frame(y = as.vector(panel$Y), size = panel$size,
             trait = factor(rep(paste0("t", seq_len(p)), each = n)),
             site = factor(rep(seq_len(n), p)))
}
nested_call <- function(data, d, family = stats::poisson(), aghq = 9L, ...) {
  formula <- if (family$family == "poisson") {
    y ~ 0 + trait + latent(0 + trait | site, d = d)
  } else {
    cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = d)
  }
  environment(formula) <- environment()
  suppressMessages(gllvmTMB(formula, data, unit = "site", family = family,
    control = gllvmTMBcontrol(aghq = aghq, se = FALSE, ...)))
}
