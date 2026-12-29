## Issue #2293: default restarts can agree on an inferior Gaussian optimum
## when ordinary unique Psi sits next to a second covariance term. Extra
## starts recover the better optimum without changing n_init.

.issue_2293_data <- function(seed = 1L) {
  set.seed(seed)
  n1 <- 30L
  n2 <- 5L
  N <- n1 * n2
  A <- ape::vcv(ape::rcoal(n1), corr = TRUE)
  K <- exp(-3 * as.matrix(stats::dist(cbind(stats::runif(n1), stats::runif(n1)))))
  C <- t(chol(A))
  dd <- expand.grid(trait = 1:4, rep = seq_len(n2), sp = seq_len(n1))
  obs <- (dd$sp - 1L) * n2 + dd$rep
  x <- stats::rnorm(N)
  lon <- stats::runif(N)
  lat <- stats::runif(N)
  P <- C %*% stats::rnorm(n1) %*% t(c(.8, .5, -.4, .6)) +
    C %*% matrix(stats::rnorm(n1 * 4, sd = .4), n1)
  P2 <- t(chol(K)) %*% stats::rnorm(n1) %*% t(c(.4, -.5, .4, .6))
  S <- C %*% matrix(stats::rnorm(n1 * 4, sd = .5), n1)
  E <- stats::rnorm(N) %*% t(c(.5, .3, -.4, .5)) +
    matrix(stats::rnorm(N * 4, sd = .5), N)
  ix <- cbind(dd$sp, dd$trait)
  dd$value <- P[ix] + P2[ix] + S[ix] * x[obs] + E[cbind(obs, dd$trait)] +
    sin(5 * lon[obs]) * c(.6, -.4, .5, .3)[dd$trait]
  dd$species <- factor(rownames(A)[dd$sp], levels = rownames(A))
  dd$trait <- factor(paste0("t", dd$trait))
  dd$obs <- factor(obs)
  dd$x <- x[obs]
  rownames(A) <- colnames(A) <- levels(dd$species)
  rownames(K) <- colnames(K) <- levels(dd$species)
  list(data = dd, A = A, K = K)
}

.issue_2293_fit <- function(formula, dd, n_init = 3L) {
  suppressMessages(suppressWarnings(gllvmTMB(
    formula, data = dd, trait = "trait", unit = "obs", cluster = "species",
    silent = TRUE, control = gllvmTMBcontrol(se = FALSE, n_init = n_init)
  )))
}

test_that("#2293 default n_init stays 3 and ordinary latent restarts are unchanged", {
  expect_equal(gllvmTMBcontrol()$n_init, 3L)
  sim <- simulate_site_trait(
    n_sites = 40, n_species = 10, n_traits = 3,
    mean_species_per_site = 4,
    Lambda_B = matrix(c(1.0, 0.7, -0.3, 0.3, -0.5, 0.8), nrow = 3, ncol = 2),
    psi_B = c(0.3, 0.3, 0.3),
    seed = 7
  )
  fit <- gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2),
    data = sim$data, unit = "site",
    control = gllvmTMBcontrol(n_init = 3, init_jitter = 0.2, se = FALSE)
  )
  expect_equal(
    fit$restart_history$start_label,
    c("initial", "svd", "jitter", "jitter")
  )
})

test_that("#2293 extra starts recover the better phylo_latent optimum", {
  skip_on_cran()
  skip_if_not_installed("ape")
  fx <- .issue_2293_data(1L)
  fit <- .issue_2293_fit(
    value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
      latent(0 + trait | obs, d = 1),
    fx$data
  )
  expect_equal(fit$opt$convergence, 0L)
  expect_true(all(c("split_svd", "unique1", "unique2", "unique3", "unique4") %in%
                    fit$restart_history$start_label))
  expect_equal(sum(fit$restart_history$start_label == "jitter"), 2L)
  ## Issue default was 773.485; n_init = 20 found 764.549.
  expect_lt(fit$opt$objective, 770)
  expect_equal(fit$opt$objective, 764.548904, tolerance = 1e-3)
})

test_that("#2293 extra starts recover the phylo_latent slope optimum", {
  skip_on_cran()
  skip_if_not_installed("ape")
  fx <- .issue_2293_data(2L)
  fit <- .issue_2293_fit(
    value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, vcv = fx$A) +
      latent(0 + trait | obs, d = 1),
    fx$data
  )
  expect_equal(fit$opt$convergence, 0L)
  ## Issue default was 773.104; n_init = 20 found 750.146.
  expect_lt(fit$opt$objective, 760)
  expect_equal(fit$opt$objective, 750.1462, tolerance = 1e-3)
})
