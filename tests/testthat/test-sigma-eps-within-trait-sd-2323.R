## refs #2323, #2324: the fixed sigma_eps is 1/1000 of sd(y) unless that exceeds
## a tenth of the smallest within-trait SD (log(y) for lognormal); then it is
## 1/1000 of that SD. Fits with several families keep the sd(y) value.

sim_latent_2323 <- function(seed = 11L, small_trait4 = FALSE) {
  set.seed(seed)
  n <- 100L
  z <- stats::rnorm(n)
  E <- outer(c(.8, .6, -.5, .7), z) + matrix(stats::rnorm(4L * n, 0, .5), 4L, n)
  if (small_trait4) {
    E[4L, ] <- 0.1 * E[4L, ]
  }
  E
}

fit_latent_2323 <- function(Y, family = stats::gaussian()) {
  p <- nrow(Y)
  n <- ncol(Y)
  dd <- data.frame(
    site = factor(rep(seq_len(n), each = p)),
    trait = factor(rep(paste0("t", seq_len(p)), n)),
    value = as.vector(Y)
  )
  suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = dd, trait = "trait", unit = "site", family = family, silent = TRUE
  )))
}

sds_2323 <- function(fit) {
  unname(sqrt(diag(suppressMessages(
    gllvmTMB::extract_Sigma(fit, level = "unit", part = "total")
  )$Sigma)))
}

ll_2323 <- function(fit) suppressWarnings(as.numeric(stats::logLik(fit)))

test_that("the within-trait SD skips sparse and constant traits", {
  within_sd <- gllvmTMB:::.sigma_eps_within_trait_sd
  y <- c(1:10, seq(100, 280, by = 20), rep(7, 10), 2, 2.00001)
  trait <- rep(0:3, c(10, 10, 10, 2))
  ## Trait 3 is constant and trait 4 has two rows: neither sets the scale.
  expect_equal(within_sd(y, trait), stats::sd(1:10))
  expect_equal(within_sd(exp(y / 100), trait, log_scale = TRUE), stats::sd(1:10) / 100)
  expect_true(is.na(within_sd(c(rep(7, 10), 1, 2), rep(0:1, c(10, 2)))))
})

test_that("a lognormal latent() fit does not depend on the units of y (#2323)", {
  skip_on_cran()
  E <- sim_latent_2323()
  f0 <- fit_latent_2323(exp(E), gllvmTMB::lognormal())
  f8 <- fit_latent_2323(exp(E + 8), gllvmTMB::lognormal())
  expect_equal(f0$report$sigma_eps, 1e-3 * stats::sd(exp(E)))
  expect_equal(f8$report$sigma_eps, 1e-3 * min(apply(E, 1L, stats::sd)))
  ## Jacobian of y -> exp(8) * y over 400 observations.
  expect_equal(ll_2323(f8), ll_2323(f0) - 8 * 400, tolerance = 1e-6)
  expect_equal(sds_2323(f8), sds_2323(f0), tolerance = 1e-3)
})

test_that("trait means do not floor a Gaussian latent() residual (#2324)", {
  skip_on_cran()
  E <- sim_latent_2323(small_trait4 = TRUE)
  f0 <- fit_latent_2323(E)
  f1 <- fit_latent_2323(E + c(0, 10, 100, 1000))
  expect_equal(f0$report$sigma_eps, 1e-3 * stats::sd(as.vector(E)))
  expect_equal(f1$report$sigma_eps, 1e-3 * min(apply(E, 1L, stats::sd)))
  expect_equal(ll_2323(f1), ll_2323(f0), tolerance = 1e-5)
  expect_equal(sds_2323(f1), sds_2323(f0), tolerance = 1e-3)
})

test_that("trait units do not floor a Gaussian latent() residual (#2324)", {
  skip_on_cran()
  E <- sim_latent_2323(small_trait4 = TRUE)
  f0 <- fit_latent_2323(E)
  k <- 1000
  f1 <- fit_latent_2323(E * c(1, 1, 1, k))
  expect_equal(ll_2323(f1) + ncol(E) * log(k), ll_2323(f0), tolerance = 1e-5)
  expect_equal(sds_2323(f1) / c(1, 1, 1, k), sds_2323(f0), tolerance = 1e-3)
})

test_that("a sparse trait does not set the fixed value", {
  skip_on_cran()
  E <- sim_latent_2323()
  E[4L, ] <- NA_real_
  E[4L, 1:2] <- c(2, 2.01)
  dd <- data.frame(
    site = factor(rep(seq_len(ncol(E)), each = 4L)),
    trait = factor(rep(paste0("t", 1:4), ncol(E))),
    value = as.vector(E)
  )
  dd <- dd[!is.na(dd$value), ]
  fit <- suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = dd, trait = "trait", unit = "site", silent = TRUE
  )))
  expect_equal(fit$report$sigma_eps, 1e-3 * stats::sd(dd$value))
  expect_equal(fit$opt$convergence, 0L)
})

test_that("a mixed-family fit with a small-spread trait keeps the sd(y) value", {
  skip_on_cran()
  E <- sim_latent_2323(seed = 1L)
  E[1L, ] <- 0.01 * E[1L, ]
  set.seed(101L)
  E[4L, ] <- stats::rpois(ncol(E), 2)
  families <- list(g = stats::gaussian(), p = stats::poisson())
  attr(families, "family_var") <- "fam"
  dd <- data.frame(
    site = factor(rep(seq_len(ncol(E)), each = 4L)),
    trait = factor(rep(paste0("t", 1:4), ncol(E))),
    fam = factor(rep(c("g", "g", "g", "p"), ncol(E))),
    value = as.vector(E)
  )
  fit <- suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = dd, trait = "trait", unit = "site", silent = TRUE,
    family = families,
    control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
  )))
  expect_equal(as.numeric(fit$report$sigma_eps)[1L], 1e-3 * stats::sd(dd$value))
})
