test_that("censored Poisson bootstrap indicators follow each replacement count", {
  dat <- data.frame(
    y = c(3, 4, 2, 1, 5, 0, 3, NA_real_),
    censored = c(1, 1, 1, 1, 0, 0, 1, NA_real_)
  )
  limits <- c(3, 4, 2, 1, 0, 0, 3, 0)
  fit <- list(
    data = dat,
    formula = cbind(y, censored) ~ 1,
    tmb_data = list(
      family_id_vec = rep(21L, nrow(dat)),
      cens_limit = limits,
      is_y_observed = c(rep(1L, 7L), 0L)
    )
  )
  response <- .bootstrap_response_setup(fit, formula = fit$formula)
  expect_true(response$paired)
  expect_identical(response$censored_poisson, rep(TRUE, nrow(dat)))
  expect_identical(response$cens_limit, limits)
  expect_false(any(response$binomial))

  # Below the limit, including zero, the draw is no longer censored.
  # An uncensored row has no ceiling, even for a large replacement count.
  draw <- c(0, 2, 2, 1, 12, 0, NA_real_, 7)
  replaced <- .bootstrap_response_data(response, draw)
  yy <- replaced[[response$name]]
  expect_equal(yy[, 1L], c(0, 2, 2, 1, 12, 0, NA_real_, NA_real_))
  expect_equal(yy[, 2L], c(0, 0, 1, 1, 0, 0, NA_real_, NA_real_))
  expect_identical(replaced$y, dat$y)
  expect_identical(replaced$censored, dat$censored)

  # Cross-validation passes the observed first column back through the same
  # helper. Both original columns, including the masked row, must survive.
  original <- .bootstrap_response_data(response, dat$y)[[response$name]]
  expect_identical(original[, 1L], dat$y)
  expect_identical(original[, 2L], dat$censored)
  expect_identical(response$second, dat$censored)
})

test_that("absent and non-finite censoring limits do not censor draws", {
  fit <- list(
    data = data.frame(y = rep(2, 6L), censored = rep(1, 6L)),
    formula = cbind(y, censored) ~ 1,
    tmb_data = list(family_id_vec = rep(21L, 6L))
  )
  response <- .bootstrap_response_setup(fit, formula = fit$formula)
  expect_identical(response$cens_limit, rep(0, 6L))
  yy <- .bootstrap_response_data(response, fit$data$y)[[response$name]]
  expect_identical(yy[, 2L], rep(0, 6L))

  fit$tmb_data$cens_limit <- c(NA_real_, Inf, -Inf, 0, 0.5, 1)
  response <- .bootstrap_response_setup(fit, formula = fit$formula)
  yy <- .bootstrap_response_data(response, fit$data$y)[[response$name]]
  expect_equal(yy[, 2L], c(0, 0, 0, 0, 0, 1))
})

test_that("bootstrap_Sigma refits censored Poisson draws without failures", {
  set.seed(2177)
  dat <- expand.grid(unit = factor(1:25), trait = factor(c("a", "b")))
  u <- rep(seq(-1.5, 1.5, length.out = 25L), 2L)
  mu <- ifelse(dat$trait == "a", 1.5, 4) * exp(u)
  latent_y <- stats::rpois(nrow(dat), mu)
  ceiling <- ifelse(dat$trait == "a", 2, Inf)
  dat$y <- pmin(latent_y, ceiling)
  dat$censored <- as.numeric(latent_y >= ceiling)
  fit <- gllvmTMB(
    cbind(y, censored) ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = dat,
    family = censored_poisson(),
    unit = "unit",
    trait = "trait",
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L),
    silent = TRUE
  )
  limits <- fit$tmb_data$cens_limit
  expect_true(any(limits >= 1))
  expect_true(any(limits == 0))

  # Capture the actual refits without replacing the fitting machinery.
  fit_model <- gllvmTMB
  refits <- list()
  boot <- with_mocked_bindings(
    gllvmTMB = function(...) {
      refit <- fit_model(...)
      refits[[length(refits) + 1L]] <<- refit
      refit
    },
    .package = "gllvmTMB",
    bootstrap_Sigma(
      fit,
      n_boot = 6L,
      n_cores = 1L,
      seed = 2177,
      level = "unit",
      what = "Sigma",
      progress = FALSE
    )
  )
  expect_equal(boot$n_failed, 0L)
  expect_length(refits, 6L)
  for (refit in refits) {
    expect_s3_class(refit, "gllvmTMB_multi")
    expect_equal(refit$opt$convergence, 0L)
    expect_true(is.finite(refit$opt$objective))
    yy <- eval(refit$formula[[2L]], refit$data, environment(refit$formula))
    censored <- limits >= 1 & yy[, 1L] >= limits
    expect_equal(yy[, 2L], as.numeric(censored))
    expect_equal(refit$tmb_data$cens_limit, ifelse(censored, limits, 0))
  }
})

test_that("mixed-family paired responses update only family-specific columns", {
  set.seed(2177)
  dat <- expand.grid(unit = factor(1:10), trait = factor(letters[1:4]))
  counts <- c(0, 1, 0, 2, 1, 3, 2, 4, 5, 3)
  successes <- c(1, 0, 2, 1, 3, 2, 4, 3, 5, 4)
  dat$y <- c(
    pmin(counts, 2),
    successes,
    stats::rnorm(10L, mean = counts),
    stats::rpois(10L, lambda = counts + 1)
  )
  dat$second <- c(as.numeric(counts >= 2), 5 - successes, rep(0, 20L))
  dat <- dat[sample.int(nrow(dat)), , drop = FALSE]
  fit <- gllvmTMB(
    cbind(y, second) ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = dat,
    family = list(
      a = censored_poisson(),
      b = stats::binomial(),
      c = stats::gaussian(),
      d = stats::poisson()
    ),
    unit = "unit",
    trait = "trait",
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L),
    silent = TRUE
  )
  response <- .bootstrap_response_setup(fit)
  cp <- fit$data$trait == "a"
  b <- fit$data$trait == "b"
  other <- !cp & !b
  expect_identical(response$censored_poisson, cp)
  expect_identical(response$binomial, b)

  original <- .bootstrap_response_data(response, fit$data$y)[[response$name]]
  expect_equal(original[, 1L], fit$data$y)
  expect_equal(original[, 2L], fit$data$second)

  draw <- fit$data$y
  draw[cp] <- 0
  draw[b] <- rep(c(0, 5), length.out = sum(b))
  draw[other] <- draw[other] + 1
  yy <- .bootstrap_response_data(response, draw)[[response$name]]
  expect_equal(yy[, 1L], draw)
  expect_equal(yy[cp, 2L], rep(0, sum(cp)))
  expect_equal(yy[b, 2L], 5 - draw[b])
  expect_equal(rowSums(yy[b, , drop = FALSE]), rep(5, sum(b)))
  expect_equal(yy[other, 2L], fit$data$second[other])
})
