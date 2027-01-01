# The two source roots act on standard normal coefficients. A loading
# column changes the left source's shared trait axis, while zero diagonal
# SDs remove only the corresponding trait-specific terms.
compoisson_objective_fixture <- function() {
  group <- rep(1:5, each = 6L)
  trait <- rep(rep(1:3, each = 2L), times = 5L)
  kernels <- list(0.45 ^ abs(outer(1:5, 1:5, "-")), diag(5))
  parameters <- list(intercept = c(-0.3, 0.25, 0.48), log_exponent = log(1.25),
    sd_left = c(0, 0.45, 0.3), sd_right = c(0.35, 0.5, 0.2),
    loading_left = matrix(c(0.28, -0.18, 0.21), ncol = 1L),
    loading_right = matrix(numeric(), nrow = 3L, ncol = 0L),
    latent_left = matrix(seq(-0.5, 0.6, length.out = 20L), nrow = 5L),
    latent_right = matrix(seq(0.3, -0.35, length.out = 15L), nrow = 5L))
  list(group = group, trait = trait, kernels = kernels, parameters = parameters)
}

compoisson_direct_eta <- function(parameters, roots, group, trait) {
  effect <- function(root, latent, sd, loading) {
    columns <- root %*% latent
    output <- sweep(columns[, seq_along(sd), drop = FALSE], 2L, sd, "*")
    if (ncol(loading)) {
      output <- output + columns[, length(sd) + seq_len(ncol(loading)), drop = FALSE] %*% t(loading)
    }
    output
  }
  left <- effect(roots[[1L]], parameters$latent_left, parameters$sd_left,
                 parameters$loading_left)
  right <- effect(roots[[2L]], parameters$latent_right, parameters$sd_right,
                  parameters$loading_right)
  parameters$intercept[trait] + (left + right)[cbind(group, trait)]
}

compoisson_direct_logz <- function(eta, exponent, support = 90L) {
  index <- 0:support
  vapply(eta, function(point) {
    terms <- index * point - exponent * lgamma(index + 1)
    peak <- max(terms)
    peak + log(sum(exp(terms - peak)))
  }, numeric(1L))
}

test_that("the installed TMB objective keeps normalized COM-Poisson scores and gradients", {
  withr::local_seed(48219L)
  fixture <- compoisson_objective_fixture()
  p <- fixture$parameters
  roots <- lapply(fixture$kernels, function(kernel) t(chol(kernel)))
  group <- fixture$group
  trait <- fixture$trait
  eta <- compoisson_direct_eta(p, roots, group, trait)
  support <- 0:90
  y <- vapply(eta, function(point) {
    sample(support, size = 1L, prob = exp(support * point - exp(p$log_exponent) * lgamma(support + 1)))
  }, integer(1L))
  y[4L] <- NA_integer_
  keep <- seq_along(y) != 21L
  use <- !is.na(y) & keep
  data <- .compoisson_rank_data(y, group, trait, fixture$kernels, keep)
  expect_equal(sum(data$observed_count), sum(use))
  expect_equal(sum(data$count_sum), sum(y[use]))
  expect_equal(sum(data$log_factorial_sum), sum(lgamma(y[use] + 1)))
  tape <- TMB::MakeADFun(data, p, DLL = "gllvmTMB", silent = TRUE)
  direct <- function(theta) {
    parameters <- tape$env$parList(theta)
    eta <- compoisson_direct_eta(parameters, roots, group[use], trait[use])
    nu <- exp(parameters$log_exponent)
    log_y <- y[use] * eta - nu * lgamma(y[use] + 1) - compoisson_direct_logz(eta, nu)
    -(sum(log_y) + sum(dnorm(parameters$latent_left, log = TRUE)) +
        sum(dnorm(parameters$latent_right, log = TRUE)))
  }
  par <- tape$par
  h <- 1e-5
  numeric_gradient <- vapply(seq_along(par), function(i) {
    step <- rep(0, length(par))
    step[i] <- h
    (direct(par + step) - direct(par - step)) / (2 * h)
  }, numeric(1L))
  expect_equal(tape$fn(par), direct(par), tolerance = 1e-10)
  expect_lt(max(abs(as.vector(tape$gr(par)) - numeric_gradient)), 1e-7)
  expect_lt(.compoisson_rank_tail(tape$report(), exp(p$log_exponent),
                                 data$support_log_factorial), 1e-11)
})

test_that("rank zero with zero diagonal variance gives the normalized Poisson limit", {
  f <- compoisson_objective_fixture()
  p <- f$parameters
  p$sd_left[] <- p$sd_right[] <- 0
  p$log_exponent <- 0
  p$loading_left <- p$loading_right
  p$latent_left <- p$latent_right
  counts <- rep(c(0L, 2L, 1L, 3L, 0L, 1L), times = 5L)
  reversible <- .compoisson_rank_data(counts, f$group, f$trait, f$kernels)
  tape <- TMB::MakeADFun(reversible, p, random = c("latent_left", "latent_right"),
                        DLL = "gllvmTMB", silent = TRUE)
  expect_equal(-as.numeric(tape$fn()), sum(dpois(counts, exp(p$intercept[f$trait]), log = TRUE)),
               tolerance = 1e-9)
  expect_equal(tape$report()$eta, p$intercept[reversible$trait_index + 1L],
               tolerance = 1e-10)
  too_short <- .compoisson_rank_data(counts, f$group, f$trait, f$kernels, support = 1L)
  unsafe <- TMB::MakeADFun(too_short, p, random = c("latent_left", "latent_right"),
                          DLL = "gllvmTMB", silent = TRUE)
  unsafe$fn()
  expect_gt(.compoisson_rank_tail(unsafe$report(), 1, too_short$support_log_factorial), 1e-11)
})

test_that("COM-Poisson preparation refuses malformed observed cells and kernels", {
  f <- compoisson_objective_fixture()
  y <- rep(1L, length(f$group))
  y[1L] <- -1L
  expect_error(.compoisson_rank_data(y, f$group, f$trait, f$kernels), "nonnegative integer")
  expect_silent(.compoisson_rank_data(y, f$group, f$trait, f$kernels, y >= 0))
  expect_error(.compoisson_rank_data(abs(y), f$group, f$trait, f$kernels, f$trait != 2L),
               "count for every trait")
  f$kernels[[2L]][] <- 1
  expect_error(.compoisson_rank_data(abs(y), f$group, f$trait, f$kernels), "positive definite")
})

test_that("ordinary Poisson fits still dispatch to the package's main objective", {
  f <- compoisson_objective_fixture()
  data <- data.frame(unit = factor(f$group), trait = factor(f$trait),
                     value = rep(c(0L, 2L, 1L, 3L, 0L, 4L), times = 5L))
  fit <- suppressMessages(gllvmTMB(value ~ 0 + trait, data = data, unit = "unit",
                                   trait = "trait", family = stats::poisson(),
                                   control = gllvmTMBcontrol(se = FALSE)))
  mean <- ave(data$value, data$trait)
  expect_equal(as.numeric(stats::logLik(fit)), sum(dpois(data$value, mean, log = TRUE)),
               tolerance = 1e-8)
})
