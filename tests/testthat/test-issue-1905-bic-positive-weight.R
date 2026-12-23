## refs #1905: BIC() and select_lv() count the observed rows that enter the
## likelihood with positive weight. nobs() keeps its rule: every observed
## response, zero-weight rows included, masked responses excluded.

.bic1905_data <- function(n_unit = 30L, seed = 1905L) {
  set.seed(seed)
  z <- rnorm(n_unit)
  data.frame(
    unit = factor(rep(seq_len(n_unit), each = 3L)),
    trait = factor(rep(c("a", "b", "c"), times = n_unit)),
    value = as.vector(rbind(0.8 * z, 0.6 * z, -0.5 * z)) + rnorm(3L * n_unit, sd = 0.5)
  )
}

.bic1905_fit <- function(dat, ..., rhs = "0 + trait + latent(0 + trait | unit, d = 1)") {
  suppressMessages(suppressWarnings(gllvmTMB(
    stats::as.formula(paste("value ~", rhs)),
    data = dat, unit = "unit", silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  )))
}

test_that("the BIC count drops zero-weight rows and nobs() keeps them (#1905)", {
  skip_on_cran()
  dat <- .bic1905_data()
  w <- rep(1, nrow(dat))
  w[1:5] <- 0
  fit <- .bic1905_fit(dat, weights = w, rhs = "0 + trait")
  expect_identical(as.integer(stats::nobs(fit)), nrow(dat))
  expect_identical(as.integer(.gllvmTMB_bic_n(fit)), nrow(dat) - 5L)
  ## Zero and one weights still make a weighted objective in this package, so
  ## BIC() refuses this fit as before; the count is what a BIC would use.
  expect_error(
    stats::BIC(fit),
    class = "gllvmTMB_weighted_objective_no_information_criterion"
  )
})

test_that("masked responses are in neither count (#1905)", {
  skip_on_cran()
  dat <- .bic1905_data()
  dat$value[c(2L, 11L, 40L)] <- NA_real_
  fit <- .bic1905_fit(dat, missing = miss_control(response = "include"))
  n_obs <- nrow(dat) - 3L
  expect_identical(as.integer(stats::nobs(fit)), n_obs)
  expect_identical(as.integer(.gllvmTMB_bic_n(fit)), n_obs)
  ll <- suppressWarnings(stats::logLik(fit))
  expect_identical(as.integer(attr(ll, "nobs")), n_obs)
  expect_equal(
    suppressWarnings(stats::BIC(fit)),
    -2 * as.numeric(ll) + attr(ll, "df") * log(n_obs)
  )
})

test_that("binomial trial counts given as weights are not likelihood weights (#1905)", {
  skip_on_cran()
  set.seed(5L)
  dat <- data.frame(
    unit = factor(rep(1:25, each = 2L)),
    trait = factor(rep(c("a", "b"), times = 25L)),
    size = rep(c(4L, 7L), length.out = 50L)
  )
  dat$value <- stats::rbinom(50L, dat$size, 0.4)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait, data = dat, unit = "unit", family = binomial(),
    weights = dat$size, silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_identical(as.integer(.gllvmTMB_bic_n(fit)), 50L)
  expect_identical(as.integer(stats::nobs(fit)), 50L)
  ll <- suppressWarnings(stats::logLik(fit))
  expect_equal(
    suppressWarnings(stats::BIC(fit)),
    -2 * as.numeric(ll) + attr(ll, "df") * log(50)
  )
})

## No fitting route returns an ordinary likelihood with a zero-weight row
## today: non-binomial zero weights make a weighted objective (refused above)
## and a binomial row needs at least one trial. The stored weights of a
## unit-weight fit are therefore set to zero here, to check the arithmetic that
## BIC() applies when the two counts differ.
test_that("BIC() uses the positive-weight count for one and several fits (#1905)", {
  skip_on_cran()
  dat <- .bic1905_data()
  fit1 <- .bic1905_fit(dat)
  fit0 <- .bic1905_fit(dat, rhs = "0 + trait")
  n <- nrow(dat)
  bic_at <- function(fit, n) {
    ll <- suppressWarnings(stats::logLik(fit))
    -2 * as.numeric(ll) + attr(ll, "df") * log(n)
  }
  expect_equal(suppressWarnings(stats::BIC(fit1)), bic_at(fit1, n))

  fit1z <- fit1
  fit1z$tmb_data$weights_i[1:6] <- 0
  expect_identical(as.integer(stats::nobs(fit1z)), n)
  expect_identical(
    as.integer(attr(suppressWarnings(stats::logLik(fit1z)), "nobs")), n
  )
  expect_identical(as.integer(.gllvmTMB_bic_n(fit1z)), n - 6L)

  one <- suppressWarnings(stats::BIC(fit1z))
  expect_type(one, "double")
  expect_length(one, 1L)
  expect_equal(one, bic_at(fit1z, n - 6L))
  expect_gt(abs(one - bic_at(fit1z, n)), 1e-6)

  tab <- suppressWarnings(stats::BIC(fit0, fit1z))
  expect_s3_class(tab, "data.frame")
  expect_named(tab, c("df", "BIC"))
  expect_identical(rownames(tab), c("fit0", "fit1z"))
  expect_equal(tab$BIC, c(bic_at(fit0, n), bic_at(fit1z, n - 6L)))
  expect_equal(
    tab$df,
    c(attr(suppressWarnings(stats::logLik(fit0)), "df"),
      attr(suppressWarnings(stats::logLik(fit1z)), "df"))
  )
  ## AIC() does not depend on the count.
  expect_equal(suppressWarnings(stats::AIC(fit1z)), suppressWarnings(stats::AIC(fit1)))
})

test_that("select_lv() takes its bic from the positive-weight count, aicc from nobs (#1905)", {
  skip_on_cran()
  dat <- .bic1905_data()
  local_mocked_bindings(
    .gllvmTMB_bic_n = function(object) 17L,
    .package = "gllvmTMB"
  )
  sel <- suppressMessages(suppressWarnings(select_lv(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = dat, unit = "unit", d_max = 2L, silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  tab <- sel$table
  ok <- is.finite(tab$logLik)
  expect_true(any(ok))
  expect_equal(tab$bic[ok], -2 * tab$logLik[ok] + tab$npar[ok] * log(17))
  n <- nrow(dat)
  expect_equal(
    tab$aicc[ok],
    tab$aic[ok] + 2 * tab$npar[ok] * (tab$npar[ok] + 1) / (n - tab$npar[ok] - 1)
  )
})
