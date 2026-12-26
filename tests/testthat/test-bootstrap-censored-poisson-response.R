## Regression tests for #2177: parametric bootstrap refits of a
## censored_poisson() fit must re-decide the censoring indicator from
## each simulated count, not reuse the original data's indicator.

.bootstrap_censored_poisson_fixture <- function(
  n_site = 40L,
  limit = 5,
  mean = 3,
  seed = 2177L
) {
  set.seed(seed)
  n_trait <- 3L
  z <- stats::rnorm(n_site)
  lam <- c(0.5, 0.4, -0.4)
  d <- expand.grid(
    site = factor(seq_len(n_site)),
    trait = factor(paste0("t", seq_len(n_trait)))
  )
  y_true <- stats::rpois(
    nrow(d),
    exp(log(mean) + lam[as.integer(d$trait)] * z[as.integer(d$site)])
  )
  d$censored <- as.integer(y_true >= limit)
  d$y <- pmin(y_true, limit)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    cbind(y, censored) ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d,
    trait = "trait",
    unit = "site",
    family = censored_poisson(),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
  list(data = d, fit = fit, limit = limit)
}

.bootstrap_refit_censored_poisson <- function(fit, response, y) {
  suppressMessages(suppressWarnings(gllvmTMB(
    response$formula,
    data = .bootstrap_response_data(response, y),
    trait = fit$trait_col,
    unit = fit$unit_col,
    family = if (!is.null(fit$family_input)) fit$family_input else fit$family,
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
}

test_that("bootstrap response setup stores censored_poisson limits", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  r <- .bootstrap_response_setup(fx$fit)
  expect_true(r$paired)
  expect_true(any(r$censored_poisson))
  expect_equal(r$cens_limit, as.numeric(fx$fit$tmb_data$cens_limit))
  expect_gt(sum(r$cens_limit >= 1), 0)
})

test_that("zero draws on previously censored rows stay uncensored and refit", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  fit <- fx$fit
  r <- .bootstrap_response_setup(fit)
  previously_censored <- r$cens_limit >= 1
  expect_true(any(previously_censored))

  y <- as.numeric(fit$tmb_data$y)
  y[previously_censored] <- 0
  rebuilt <- .bootstrap_response_data(r, y)[[r$name]]
  expect_true(all(rebuilt[previously_censored, 1L] == 0))
  expect_true(all(rebuilt[previously_censored, 2L] == 0))

  refit <- .bootstrap_refit_censored_poisson(fit, r, y)
  expect_s3_class(refit, "gllvmTMB_multi")
  expect_equal(refit$opt$convergence, 0L)
  expect_true(all(refit$tmb_data$cens_limit[previously_censored] == 0))
})

test_that("draws below the limit on previously censored rows are not labelled censored", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture(limit = 10, mean = 8, seed = 2178L)
  fit <- fx$fit
  r <- .bootstrap_response_setup(fit)
  previously_censored <- which(r$cens_limit >= 1)
  expect_gt(length(previously_censored), 0)

  y <- as.numeric(fit$tmb_data$y)
  below <- pmax(1, r$cens_limit[previously_censored] - 4)
  y[previously_censored] <- below
  rebuilt <- .bootstrap_response_data(r, y)[[r$name]]
  expect_equal(rebuilt[previously_censored, 1L], below)
  expect_true(all(rebuilt[previously_censored, 2L] == 0))

  refit <- .bootstrap_refit_censored_poisson(fit, r, y)
  expect_s3_class(refit, "gllvmTMB_multi")
  expect_true(all(refit$tmb_data$cens_limit[previously_censored] == 0))
  expect_equal(
    as.numeric(refit$tmb_data$y[previously_censored]),
    as.numeric(below)
  )
})

test_that("draws that still reach the stored limit stay right-censored", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  fit <- fx$fit
  r <- .bootstrap_response_setup(fit)
  previously_censored <- r$cens_limit >= 1
  y <- as.numeric(fit$tmb_data$y)
  y[previously_censored] <- r$cens_limit[previously_censored]
  rebuilt <- .bootstrap_response_data(r, y)[[r$name]]
  expect_equal(
    rebuilt[previously_censored, 1L],
    r$cens_limit[previously_censored]
  )
  expect_true(all(rebuilt[previously_censored, 2L] == 1))
})

test_that("simulate() draws rebuild a censoring indicator that matches the stored limits", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  fit <- fx$fit
  r <- .bootstrap_response_setup(fit)
  y <- simulate(fit, nsim = 1, seed = 11)[, 1L]
  rebuilt <- .bootstrap_response_data(r, y)[[r$name]]
  previously_censored <- r$cens_limit >= 1
  expect_equal(
    rebuilt[previously_censored, 2L],
    as.numeric(y[previously_censored] >= r$cens_limit[previously_censored])
  )
  expect_true(all(rebuilt[!previously_censored, 2L] == 0))
})

test_that("original censored_poisson responses round-trip through bootstrap data", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  fit <- fx$fit
  r <- .bootstrap_response_setup(fit)
  y <- as.numeric(fit$tmb_data$y)
  rebuilt <- .bootstrap_response_data(r, y)[[r$name]]
  expect_equal(as.numeric(rebuilt[, 1L]), y)
  expect_equal(as.numeric(rebuilt[, 2L]), as.numeric(r$cens_limit >= 1))
})

test_that("bootstrap_Sigma refits of a censored fit receive recomputed indicators", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  fit <- fx$fit
  seen <- list()
  with_mocked_bindings(
    gllvmTMB = function(...) {
      seen[[length(seen) + 1L]] <<- list(...)
      fit
    },
    .package = "gllvmTMB",
    suppressWarnings(bootstrap_Sigma(
      fit,
      n_boot = 4,
      seed = 11,
      progress = FALSE
    ))
  )
  expect_length(seen, 4)
  original_limit <- as.numeric(fit$tmb_data$cens_limit)
  previously_censored <- original_limit >= 1
  saw_zero_on_previously_censored <- FALSE
  saw_below_limit_uncensored <- FALSE
  for (a in seen) {
    yy <- eval(a$formula[[2L]], a$data, environment(a$formula))
    expect_true(is.matrix(yy) && ncol(yy) == 2L)
    y <- as.numeric(yy[, 1L])
    cens <- as.numeric(yy[, 2L])
    expect_equal(
      cens[previously_censored],
      as.numeric(y[previously_censored] >= original_limit[previously_censored])
    )
    expect_true(all(cens[!previously_censored] == 0))
    if (any(previously_censored & y == 0)) {
      saw_zero_on_previously_censored <- TRUE
      expect_true(all(cens[previously_censored & y == 0] == 0))
    }
    below <- previously_censored & y < original_limit
    if (any(below)) {
      saw_below_limit_uncensored <- TRUE
      expect_true(all(cens[below] == 0))
    }
  }
  expect_true(saw_below_limit_uncensored)
})

test_that("bootstrap_Sigma succeeds on a censored_poisson fit with censored rows", {
  skip_on_cran()
  fx <- .bootstrap_censored_poisson_fixture()
  boot <- suppressWarnings(bootstrap_Sigma(
    fx$fit,
    n_boot = 4,
    seed = 11,
    progress = FALSE
  ))
  expect_equal(boot$n_failed, 0L)
  expect_true(all(is.finite(unlist(boot$ci_lower, use.names = FALSE))))
})

test_that("an all-uncensored censored_poisson fit still bootstraps", {
  skip_on_cran()
  set.seed(3)
  n_site <- 24L
  dat <- data.frame(
    site = factor(rep(seq_len(n_site), 2)),
    trait = factor(rep(c("t1", "t2"), each = n_site)),
    y = c(stats::rpois(n_site, 3), stats::rpois(n_site, 4))
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat,
    family = censored_poisson(),
    unit = "site",
    trait = "trait",
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
  r <- .bootstrap_response_setup(fit)
  expect_false(r$paired)
  y <- simulate(fit, nsim = 1, seed = 4)[, 1L]
  rebuilt <- .bootstrap_response_data(r, y)
  expect_equal(as.numeric(rebuilt[[r$name]]), as.numeric(y))
  boot <- suppressWarnings(bootstrap_Sigma(
    fit,
    n_boot = 3,
    seed = 5,
    progress = FALSE
  ))
  expect_equal(boot$n_failed, 0L)
})
