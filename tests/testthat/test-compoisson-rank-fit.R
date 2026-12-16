test_that("the internal COM-Poisson scorer keeps the fitted parameters and measured denominator", {
  y <- c(1L, 2L, 0L, 3L, 2L, 1L, NA_integer_, 2L)
  traits <- rep(c(1L, 2L), times = 4L)
  groups <- rep(1:4, each = 2L)
  kernels <- list(0.5 ^ abs(outer(1:4, 1:4, "-")), diag(4))
  keep <- groups <= 3L
  train <- .compoisson_rank_data(y, groups, traits, kernels, keep)
  full <- .compoisson_rank_data(y, groups, traits, kernels)
  tape <- .compoisson_rank_tape(train, c(0L, 0L))
  par <- tape$par
  par[names(par) %in% c("sd_left", "sd_right")] <- 0
  eta <- par[names(par) == "intercept"]
  checked <- .compoisson_rank_evaluate(tape, par, train)
  fit <- list(ranks = c(0L, 0L), packed = par, loglik = -checked$loss,
              nobs = sum(train$observed_count))
  held <- .compoisson_rank_held_score(fit, full)
  expect_equal(held$n_train, 6)
  expect_equal(held$n_held, 1)
  expect_equal(held$log_score, dpois(2, exp(eta[2L]), log = TRUE), tolerance = 1e-9)
  expect_error(.compoisson_rank_held_score(fit, train), "valid held-block score")
  expect_error(.compoisson_rank_tape(train, c(0L, 2L)), "ranks zero and one")

  par[names(par) == "log_exponent"] <- -1000
  expect_error(.compoisson_rank_evaluate(tape, par, train), "finite positive domain")
})
