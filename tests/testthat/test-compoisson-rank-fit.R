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

test_that("the alternate double-loading start changes only the right source signs", {
  y <- rep(c(1L, 2L, 1L, 3L, 2L, 1L), times = 2)
  groups <- rep(1:4, each = 3L)
  traits <- rep(1:3, times = 4L)
  kernels <- list(0.5 ^ abs(outer(1:4, 1:4, "-")), diag(4))
  train <- .compoisson_rank_data(y, groups, traits, kernels)
  ranks <- c(1L, 1L)
  base <- .compoisson_rank_tape(train, ranks, exponent = 1.1, scale = 0.8)$par
  alternate <- .compoisson_rank_tape(train, ranks, exponent = 1.1, scale = 0.8,
                                     right_loading_sign = c(1, -1))$par
  right <- names(base) == "loading_right"
  expect_equal(alternate[right], base[right] * c(1, -1, 1))
  expect_identical(alternate[!right], base[!right])
})

test_that("a failed COM-Poisson comparison retains the reason from each training start", {
  local_mocked_bindings(
    .compoisson_rank_fit_start = function(data, ranks, exponent, scale, ...) {
      list(loglik = NA_real_, diagnostic = sprintf("Stopped at exponent %.2f.", exponent))
    },
    .package = "gllvmTMB"
  )
  fit <- .compoisson_rank_fit(NULL, c(1L, 1L))
  expect_false(fit$converged)
  expect_null(fit$fit)
  expect_length(fit$attempts, 3L)
  expect_match(fit$diagnostic, "Start 1 (Stopped at exponent 0.85.)", fixed = TRUE)
  expect_match(fit$diagnostic, "Start 2 (Stopped at exponent 1.35.)", fixed = TRUE)
  expect_match(fit$diagnostic, "Start 3 (Stopped at exponent 1.10.)", fixed = TRUE)
})
