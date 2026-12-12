# G10-F1: grouped predictive statistics must ignore masked responses.
#
# With missing = miss_control(response = "include") a missing response cell is
# kept in the model rows but masked out of the likelihood; its y slot holds the
# sentinel 0. predictive_check(type = "stat_grouped") used to aggregate that
# sentinel as if it were data, biasing the observed mean / median /
# zero fraction towards zero.

make_g10f1_masked_fit <- function() {
  set.seed(1212L)
  long <- data.frame(
    site = factor(rep(1:24, each = 2L)),
    trait = factor(rep(c("a", "b"), 24L)),
    value = rnorm(48L, mean = 5, sd = 0.5)
  )
  ## Mask several cells of trait "a" and one of trait "b".
  masked <- c(1L, 5L, 9L, 13L, 17L, 4L)
  long$value[masked] <- NA_real_
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L),
    data = long, trait = "trait", unit = "site", family = gaussian(),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  list(fit = fit, long = long, masked = masked)
}

test_that("stat_grouped observed statistics skip masked responses (G10-F1)", {
  skip_on_cran()
  testthat::skip_if_not_installed("ggplot2")
  m <- make_g10f1_masked_fit()
  expect_true(any(m$fit$tmb_data$is_y_observed == 0L))
  seen <- m$long[!is.na(m$long$value), ]

  for (stat in c("mean", "median", "zero_fraction")) {
    p <- predictive_check(
      m$fit, type = "stat_grouped", stat = stat,
      ndraws = 6L, seed = 11L, condition_on_RE = TRUE
    )
    d <- attr(p, "gllvmTMB_diagnostic")$data
    fun <- switch(
      stat,
      mean = mean,
      median = stats::median,
      zero_fraction = function(x) mean(x == 0)
    )
    expected <- tapply(seen$value, as.character(seen$trait), fun)
    got <- stats::setNames(d$observed, as.character(d$group))
    expect_equal(got[names(expected)], expected, tolerance = 1e-12,
                 ignore_attr = TRUE, info = stat)
  }
  ## The old behaviour pulled the "a" mean far below 5 through the zeros.
  p_mean <- predictive_check(
    m$fit, type = "stat_grouped", stat = "mean",
    ndraws = 6L, seed = 11L, condition_on_RE = TRUE
  )
  d_mean <- attr(p_mean, "gllvmTMB_diagnostic")$data
  expect_gt(min(d_mean$observed), 4)
})

test_that("stat_grouped simulated bands skip masked rows too (G10-F1)", {
  skip_on_cran()
  testthat::skip_if_not_installed("ggplot2")
  m <- make_g10f1_masked_fit()
  draws <- gllvmTMB:::.gllvmTMB_predictive_draws(
    m$fit, nsim = 5L, seed = 3L, condition_on_RE = TRUE
  )
  expect_equal(draws$observed_mask, as.integer(m$fit$tmb_data$is_y_observed))
  ## Plant an absurd simulated value in the masked cells: it must not move any
  ## grouped band, because those cells are not data.
  poisoned <- draws
  poisoned$simulations[draws$observed_mask == 0L, ] <- 1e6
  g_clean <- gllvmTMB:::.gllvmTMB_plot_stat_grouped(draws, "trait", "mean")$data
  g_poison <- gllvmTMB:::.gllvmTMB_plot_stat_grouped(poisoned, "trait", "mean")$data
  expect_equal(g_poison$sim_high, g_clean$sim_high)
  expect_lt(max(g_poison$sim_high), 1e3)
})
