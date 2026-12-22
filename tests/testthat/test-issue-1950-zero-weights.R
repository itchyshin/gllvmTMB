.issue1950_data <- function() {
  set.seed(48)
  data.frame(
    site = factor(rep(1:10, each = 2)),
    trait = factor(rep(c("a", "b"), times = 10)),
    value = rnorm(20)
  )
}

.issue1950_fit <- function(dat, w, ...) {
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, unit = "site", weights = w, silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  )))
}

test_that("all-zero observation weights are refused before optimization (#1950)", {
  skip_on_cran()
  dat <- .issue1950_data()
  err <- expect_error(
    .issue1950_fit(dat, rep(0, nrow(dat))),
    class = "gllvmTMB_all_zero_likelihood_weight"
  )
  expect_match(conditionMessage(err), "zero likelihood weight", fixed = TRUE)
  expect_match(conditionMessage(err), "may be zero", fixed = TRUE)

  ## A positive weight on a missing response does not rescue the fit.
  dat$value[1] <- NA_real_
  expect_error(
    .issue1950_fit(dat, c(1, rep(0, nrow(dat) - 1L)),
      missing = miss_control(response = "include")),
    class = "gllvmTMB_all_zero_likelihood_weight"
  )
})

test_that("some zero weights still fit and equal dropping those rows (#1950)", {
  skip_on_cran()
  dat <- .issue1950_data()
  w <- rep(c(1, 0), each = 10)
  fit <- .issue1950_fit(dat, w)
  fit_dropped <- .issue1950_fit(droplevels(dat[w > 0, ]), rep(1, 10))
  expect_equal(fit$opt$convergence, 0L)
  expect_equal(fit$opt$objective, fit_dropped$opt$objective, tolerance = 1e-6)
})
