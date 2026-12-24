## Regression coverage for #1900: stats::model.frame / terms / model.matrix on fits.

.gllvm_1900_fit <- function() {
  skip_if_not_installed("TMB")
  set.seed(1126L)
  d <- simulate_site_trait(
    n_sites = 28,
    n_species = 1,
    n_traits = 3,
    mean_species_per_site = 1,
    n_predictors = 1,
    seed = 1126L
  )$data
  ctrl <- gllvmTMBcontrol(loading_ridge = Inf)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + env_1 + indep(1 | site),
    data = d,
    unit = "site",
    family = gaussian(),
    control = ctrl
  )))
  expect_identical(fit$opt$convergence, 0L)
  fit
}

test_that("#1900: model.frame(fit) matches manual formula + data", {
  fit <- .gllvm_1900_fit()
  ref <- stats::model.frame(fit$formula, data = fit$data)
  out <- stats::model.frame(fit)
  expect_s3_class(out, "data.frame")
  expect_equal(out, ref)
  expect_equal(nrow(out), 84L)
})

test_that("#1900: terms(fit) and model.matrix(fit) match the training frame", {
  fit <- .gllvm_1900_fit()
  mf <- stats::model.frame(fit$formula, data = fit$data)
  expect_equal(stats::terms(fit), stats::terms(mf))
  expect_equal(
    stats::model.matrix(fit),
    stats::model.matrix(stats::terms(mf), mf)
  )
})

## The frame must hold exactly the rows the likelihood used.

.gllvm_1900_long <- function(n_sites = 40L) {
  set.seed(1900L)
  z <- stats::rnorm(n_sites)
  x <- 0.3 + 0.8 * z + stats::rnorm(n_sites, sd = 0.5)
  u <- stats::rnorm(n_sites, sd = 0.5)
  data.frame(
    site = factor(rep(seq_len(n_sites), each = 2L)),
    trait = factor(rep(c("t1", "t2"), n_sites)),
    x = rep(x, each = 2L),
    z = rep(z, each = 2L),
    value = as.vector(rbind(0.7 + x + u, -0.2 + x + u)) +
      stats::rnorm(2L * n_sites, sd = 0.4)
  )
}

test_that("#1900: model.frame(fit) has nobs(fit) rows with missing responses", {
  skip_on_cran()
  d <- .gllvm_1900_long()
  d$value[c(3L, 10L, 41L)] <- NA_real_
  for (mode in c("drop", "include")) {
    fit <- suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + x + indep(1 | site),
      data = d, unit = "site", family = gaussian(),
      missing = miss_control(response = mode),
      control = gllvmTMBcontrol(se = FALSE)
    )))
    expect_equal(nrow(stats::model.frame(fit)), stats::nobs(fit))
    expect_equal(nrow(stats::model.matrix(fit)), stats::nobs(fit))
    expect_false(anyNA(stats::model.response(stats::model.frame(fit))))
    observed <- fit$tmb_data$is_y_observed == 1L
    expect_equal(
      unname(as.matrix(stats::model.matrix(fit))),
      unname(as.matrix(fit$tmb_data$X_fix))[observed, , drop = FALSE],
      ignore_attr = TRUE
    )
  }
})

test_that("#1900: model.frame(fit) keeps rows with a missing mi() predictor", {
  skip_on_cran()
  d <- .gllvm_1900_long()
  d$x[as.integer(d$site) %in% c(4L, 12L, 23L)] <- NA_real_
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + (0 + trait):z + mi(x),
    data = d, family = gaussian(),
    impute = list(x = x ~ z),
    missing = miss_control(predictor = "model"),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  expect_equal(stats::nobs(fit), nrow(d))
  expect_equal(nrow(stats::model.frame(fit)), stats::nobs(fit))
})

test_that("#1900: model.matrix(fit) forwards contrasts.arg", {
  fit <- .gllvm_1900_fit()
  mf <- stats::model.frame(fit)
  expect_equal(
    stats::model.matrix(fit, contrasts.arg = list(trait = "contr.sum")),
    stats::model.matrix(stats::terms(mf), mf,
      contrasts.arg = list(trait = "contr.sum"))
  )
})

test_that("#1900: model.matrix(fit) keeps the contrasts used in the fit", {
  d <- .gllvm_1900_long()
  d$group <- factor(rep(rep(c("a", "b", "c", "d"), 10L), each = 2L))
  fit <- withr::with_options(
    list(contrasts = c("contr.sum", "contr.poly")),
    suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + group + indep(1 | site),
      data = d, unit = "site", family = gaussian(),
      control = gllvmTMBcontrol(se = FALSE)
    )))
  )
  X <- withr::with_options(
    list(contrasts = c("contr.treatment", "contr.poly")),
    stats::model.matrix(fit)
  )
  expect_identical(colnames(X), names(stats::coef(fit)))
  expect_equal(unname(X[, ]), unname(as.matrix(fit$tmb_data$X_fix)[, ]))
})

test_that("#1900: model.frame(fit, data = ) still builds a frame for new data", {
  fit <- .gllvm_1900_fit()
  new <- fit$data[1:5, ]
  expect_equal(
    stats::model.frame(fit, data = new),
    stats::model.frame(fit$formula, data = new)
  )
})
