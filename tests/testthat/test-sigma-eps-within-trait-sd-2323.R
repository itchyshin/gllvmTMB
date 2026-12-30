## refs #2323, #2324: the fixed sigma_eps comes from the within-trait SD of each
## residual family (log(y) for lognormal), not from sd(y) pooled on the raw scale.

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

test_that("the pin uses the smallest within-trait SD (#2324)", {
  pin_sd <- gllvmTMB:::.sigma_eps_within_trait_sd
  y <- c(1, 2, 3, 100, 120, 140, 7, 7, 7, 5)
  trait <- c(0, 0, 0, 1, 1, 1, 2, 2, 2, 3)
  ## Trait 3 is constant and trait 4 has one row: neither sets the scale.
  expect_equal(pin_sd(y, trait), 1)
  expect_equal(pin_sd(exp(y), trait, log_scale = TRUE), 1)
  expect_true(is.na(pin_sd(c(7, 7, 5), c(0, 0, 1))))
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(c(2, NA), c(FALSE, TRUE)),
    c(0.002, 1e-6)
  )
})

test_that("a lognormal latent() fit does not depend on the units of y (#2323)", {
  skip_on_cran()
  E <- sim_latent_2323()
  f0 <- fit_latent_2323(exp(E), gllvmTMB::lognormal())
  f8 <- fit_latent_2323(exp(E + 8), gllvmTMB::lognormal())
  expect_equal(as.numeric(f8$report$sigma_eps), as.numeric(f0$report$sigma_eps))
  ## Jacobian of y -> exp(8) * y over 400 observations.
  expect_equal(ll_2323(f8), ll_2323(f0) - 8 * 400, tolerance = 1e-6)
  expect_equal(sds_2323(f8), sds_2323(f0), tolerance = 1e-3)
})

test_that("trait means do not floor a Gaussian latent() residual (#2324)", {
  skip_on_cran()
  E <- sim_latent_2323(small_trait4 = TRUE)
  f0 <- fit_latent_2323(E)
  f1 <- fit_latent_2323(E + c(0, 10, 100, 1000))
  expect_equal(as.numeric(f1$report$sigma_eps), as.numeric(f0$report$sigma_eps))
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

test_that("lognormal rows of a mixed fit are pinned from log(y) (#2323)", {
  skip_on_cran()
  set.seed(3L)
  n <- 60L
  z <- stats::rnorm(n)
  g <- 0.8 * z + stats::rnorm(n, sd = 0.5)
  l <- 0.6 * z + stats::rnorm(n, sd = 0.5)
  families <- list(g = stats::gaussian(), l = gllvmTMB::lognormal())
  attr(families, "family_var") <- "fam"
  dd <- data.frame(
    site = factor(rep(seq_len(n), 2L)),
    trait = factor(rep(c("g", "l"), each = n)),
    fam = factor(rep(c("g", "l"), each = n)),
    value = c(g, exp(l + 8))
  )
  fit <- suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = dd, trait = "trait", unit = "site", silent = TRUE,
    family = families,
    control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
  )))
  expect_equal(
    as.numeric(fit$report$sigma_eps),
    1e-3 * c(stats::sd(g), stats::sd(l))
  )
})
