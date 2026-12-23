## refs #1941: simulate() returns NA on masked response rows.

.issue_1941_fit <- function(family = gaussian()) {
  set.seed(1126L)
  long <- data.frame(
    site = factor(rep(1:12, each = 2L)),
    trait = factor(rep(c("a", "b"), 12L)),
    value = if (family$family == "poisson") rpois(24, 6) + 1 else rnorm(24)
  )
  long$value[7L] <- NA_real_
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L),
    data = long, trait = "trait", unit = "site", family = family,
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE)
  )))
}

test_that("simulate() is NA on masked rows, and only there, when response = include", {
  skip_on_cran()
  fit <- .issue_1941_fit()
  ## The saturated-residual warning is not the subject here.
  rq <- suppressWarnings(
    residuals(fit, type = "randomized_quantile", seed = 99L)
  )
  expect_true(is.na(rq$residual[7L]))
  for (conditional in c(FALSE, TRUE)) {
    sm <- simulate(fit, nsim = 3L, seed = 1L, condition_on_RE = conditional)
    expect_equal(dim(sm), c(24L, 3L))
    expect_true(all(is.na(sm[7L, ])))
    expect_true(all(is.finite(sm[-7L, ])))
  }
})

test_that("predictive_check() leaves masked rows out of the observed side", {
  skip_on_cran()
  skip_if_not_installed("ggplot2")
  fit <- .issue_1941_fit(poisson())
  root <- predictive_check(fit, type = "rootogram", ndraws = 5L, seed = 1L)
  ## 24 rows, one masked; every observed count is at least 1.
  expect_equal(sum(root$data$observed), 23L)
  expect_equal(sum(root$data$observed[root$data$count == 0L]), 0L)
  expect_equal(sum(root$data$expected), 23)
  grouped <- predictive_check(
    fit, type = "stat_grouped", stat = "zero_fraction", ndraws = 5L, seed = 1L
  )
  expect_equal(grouped$data$observed, c(0, 0))
  rank_res <- residuals(fit, type = "simulation_rank", nsim = 20L, seed = 1L)
  expect_identical(which(rank_res$status != "ok"), 7L)
  expect_identical(rank_res$status[7L], "missing_response")
})
