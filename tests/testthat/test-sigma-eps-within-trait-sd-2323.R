## refs #2323, #2324: the fixed sigma_eps is 1/1000 of sd(y), as on main, except
## in a Gaussian ML fit with one complete row per unit and trait, no other tier
## and at most one latent factor. There, if it exceeds a tenth of the smallest within-trait SD, it is
## 1/1000 of that SD. Every other fit keeps the sd(y) value.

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
  expect_true(is.na(within_sd(c(rep(7, 10), 1, 2), rep(0:1, c(10, 2)))))
})

## Data whose fourth trait has a small spread, so that the narrow rule would
## apply if the fit were of the admitted kind.
long_2323 <- function(E) {
  dd <- data.frame(
    site = factor(rep(seq_len(ncol(E)), each = nrow(E))),
    trait = factor(rep(paste0("t", seq_len(nrow(E))), ncol(E))),
    value = as.vector(E)
  )
  dd[!is.na(dd$value), ]
}

small_E_2323 <- function() {
  E <- sim_latent_2323()
  E[4L, ] <- E[4L, ] / 200
  E + c(0, 10, 100, 1000)
}

pin_fit_2323 <- function(dd, formula = value ~ 0 + trait +
                           latent(0 + trait | site, d = 1), ...) {
  suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
    formula, data = dd, trait = "trait", unit = "site", silent = TRUE, ...,
    control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
  )))
}

## The value main fixes: 1/1000 of sd(y), pooled over all rows.
expect_main_pin_2323 <- function(fit, y) {
  expect_equal(as.numeric(fit$report$sigma_eps)[1L], 1e-3 * stats::sd(y))
}

test_that("a complete single-level ML fit takes the within-trait value", {
  skip_on_cran()
  E <- small_E_2323()
  fit <- pin_fit_2323(long_2323(E))
  expect_equal(fit$report$sigma_eps, 1e-3 * stats::sd(E[4L, ]))
})

test_that("REML keeps the sd(y) value", {
  skip_on_cran()
  dd <- long_2323(small_E_2323())
  expect_main_pin_2323(pin_fit_2323(dd, REML = TRUE), dd$value)
})

test_that("a two-tier unit and unit_obs fit keeps the sd(y) value", {
  skip_on_cran()
  set.seed(5L)
  u <- rep(seq_len(40L), each = 4L)
  E <- matrix(stats::rnorm(4L * 40L), 4L)[, u] +
    matrix(stats::rnorm(4L * 160L, 0, .5), 4L)
  E[4L, ] <- E[4L, ] / 200
  dd <- long_2323(E + c(0, 10, 100, 1000))
  dd$obs <- factor(rep(seq_len(160L), each = 4L))
  dd$site <- factor(rep(u, each = 4L))
  fit <- pin_fit_2323(dd, value ~ 0 + trait + latent(0 + trait | site, d = 1) +
    latent(0 + trait | obs, d = 1), unit_obs = "obs")
  expect_main_pin_2323(fit, dd$value)
})

test_that("a sparse trait keeps the sd(y) value", {
  skip_on_cran()
  for (m in c(2L, 10L, 20L, 50L, 99L)) {
    E <- small_E_2323()
    E[4L, -seq_len(m)] <- NA_real_
    dd <- long_2323(E)
    expect_main_pin_2323(pin_fit_2323(dd), dd$value)
  }
})

test_that("a missing response or a missing cell in any trait keeps sd(y)", {
  skip_on_cran()
  E <- small_E_2323()
  E[1L, 7L] <- NA_real_
  dd <- long_2323(E)
  expect_main_pin_2323(pin_fit_2323(dd), dd$value)
  ## The same cell kept as a masked row.
  all_rows <- long_2323(small_E_2323())
  all_rows$value[25L] <- NA_real_
  fit <- pin_fit_2323(all_rows,
    missing = gllvmTMB::miss_control(response = "include"))
  expect_gt(fit$report$sigma_eps, 10 * 1e-3 * stats::sd(small_E_2323()[4L, ]))
})

test_that("another random effect keeps the sd(y) value", {
  skip_on_cran()
  dd <- long_2323(small_E_2323())
  dd$block <- factor(rep(rep(1:10, each = 10L), each = 4L))
  fit <- pin_fit_2323(dd, value ~ 0 + trait + (1 | block) +
    latent(0 + trait | site, d = 1))
  expect_main_pin_2323(fit, dd$value)
})

test_that("two latent factors keep the sd(y) value", {
  skip_on_cran()
  dd <- long_2323(small_E_2323())
  fit <- pin_fit_2323(dd, value ~ 0 + trait + latent(0 + trait | site, d = 2))
  expect_main_pin_2323(fit, dd$value)
})

test_that("an indep() fit with no latent factor takes the within-trait value", {
  skip_on_cran()
  E <- small_E_2323()
  fit <- pin_fit_2323(long_2323(E), value ~ 0 + trait + indep(0 + trait | site))
  expect_equal(fit$report$sigma_eps, 1e-3 * stats::sd(E[4L, ]))
})

test_that("a lognormal fit keeps the sd(y) value", {
  skip_on_cran()
  y <- long_2323(exp(sim_latent_2323() + 8))
  expect_main_pin_2323(pin_fit_2323(y, family = gllvmTMB::lognormal()), y$value)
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
  k <- 1e5
  f1 <- fit_latent_2323(E * c(1, 1, 1, k))
  expect_equal(ll_2323(f1) + ncol(E) * log(k), ll_2323(f0), tolerance = 1e-5)
  expect_equal(sds_2323(f1) / c(1, 1, 1, k), sds_2323(f0), tolerance = 1e-3)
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
