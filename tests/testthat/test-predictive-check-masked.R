# predictive_check() must ignore masked responses.
#
# With missing = miss_control(response = "include") a missing response stays in
# the model rows but is masked out of the likelihood, and its y slot holds the
# placeholder 0. The rootogram and density overlay used to count that
# placeholder as an observed zero.

make_masked_count_data <- function() {
  set.seed(1222L)
  long <- data.frame(
    site = factor(rep(seq_len(40L), each = 3L)),
    trait = factor(rep(c("a", "b", "c"), 40L)),
    value = rpois(120L, lambda = 4)
  )
  masked <- sort(sample.int(120L, 24L))
  list(complete = long, masked = masked)
}

fit_masked_count <- function(long, response = "include") {
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L, unique = FALSE),
    data = long, trait = "trait", unit = "site", family = poisson(),
    missing = miss_control(response = response),
    control = gllvmTMBcontrol(se = FALSE)
  )))
}

plotted_data <- function(fit, type, ...) {
  p <- predictive_check(
    fit, type = type, ndraws = 6L, seed = 11L, condition_on_RE = TRUE, ...
  )
  attr(p, "gllvmTMB_diagnostic")$data
}

test_that("rootogram and density overlay skip masked responses", {
  skip_on_cran()
  skip_if_not_installed("ggplot2")
  d <- make_masked_count_data()
  long <- d$complete
  long$value[d$masked] <- NA_real_
  fit <- fit_masked_count(long)
  expect_equal(which(fit$tmb_data$is_y_observed == 0L), d$masked)
  seen <- long[!is.na(long$value), ]
  n_seen <- table(seen$trait)

  ## Rootogram: observed bins are the counts of the observed rows only, and the
  ## simulated bins are built from the same number of rows.
  root <- plotted_data(fit, "rootogram", max_count = 15L)
  for (tr in levels(seen$trait)) {
    root_tr <- root[root$trait == tr & root$count <= 15L, ]
    expect_equal(
      root_tr$observed,
      tabulate(seen$value[seen$trait == tr] + 1L, nbins = 16L),
      info = tr
    )
    expect_equal(
      sum(root$expected[root$trait == tr]), as.numeric(n_seen[[tr]]),
      info = tr
    )
  }

  ## Density overlay: same rows for the observed curve and for every draw.
  dens <- plotted_data(fit, "dens_overlay")
  dens_obs <- dens[dens$source == "observed", ]
  expect_equal(dens_obs$value, seen$value)
  expect_equal(dens_obs$trait, as.character(seen$trait))
  expect_false(any(dens$.row %in% d$masked))
  expect_equal(sum(dens$source == "simulated"), 6L * nrow(seen))
})

test_that("simulated values in masked rows cannot reach either display", {
  skip_on_cran()
  skip_if_not_installed("ggplot2")
  d <- make_masked_count_data()
  long <- d$complete
  long$value[d$masked] <- NA_real_
  fit <- fit_masked_count(long)
  draws <- .gllvmTMB_predictive_draws(fit, nsim = 5L, seed = 3L)
  poisoned <- draws
  poisoned$simulations[fit$tmb_data$is_y_observed == 0L, ] <- 90

  expect_equal(
    .gllvmTMB_rootogram_data(poisoned),
    .gllvmTMB_rootogram_data(draws)
  )
  expect_equal(
    .gllvmTMB_plot_density(poisoned)$data,
    .gllvmTMB_plot_density(draws)$data
  )
})

test_that("the mask changes nothing when every response is observed", {
  skip_on_cran()
  skip_if_not_installed("ggplot2")
  d <- make_masked_count_data()
  fit <- fit_masked_count(d$complete)
  draws <- .gllvmTMB_predictive_draws(fit, nsim = 5L, seed = 3L)
  ## Draws without a mask take the original, unfiltered path.
  unmasked <- draws
  unmasked$observed_mask <- NULL
  expect_identical(
    .gllvmTMB_rootogram_data(draws),
    .gllvmTMB_rootogram_data(unmasked)
  )
  expect_identical(
    .gllvmTMB_plot_density(draws)$data,
    .gllvmTMB_plot_density(unmasked)$data
  )

  root <- plotted_data(fit, "rootogram", max_count = 15L)
  for (tr in levels(d$complete$trait)) {
    expect_equal(
      root$observed[root$trait == tr & root$count <= 15L],
      tabulate(d$complete$value[d$complete$trait == tr] + 1L, nbins = 16L),
      info = tr
    )
  }
  dens <- plotted_data(fit, "dens_overlay")
  expect_equal(nrow(dens), 7L * nrow(d$complete))
})
