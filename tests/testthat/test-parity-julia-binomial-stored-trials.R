test_that("unconditional binomial simulation uses the fitted ten-trial size", {
  skip_on_cran()
  # Same 4-trait, 60-site fixture and mean tolerance as GLLVModels.jl #1720,
  # head 5e1228e46d4bf085549459c7b9293c2df984c3d4, test/test_simulate.jl.
  # The package RNGs differ, so compare support and mean rather than draws.
  n_site <- 60L
  n_trait <- 4L
  data <- data.frame(
    site = factor(rep(seq_len(n_site), each = n_trait)),
    trait = factor(rep(seq_len(n_trait), n_site)),
    successes = 5L,
    failures = 5L
  )
  set.seed(1212)
  fit <- gllvmTMB(
    cbind(successes, failures) ~ 0 + trait +
      latent(1 | site, d = 1, unique = FALSE),
    data = data, trait = "trait", unit = "site",
    family = binomial(), control = gllvmTMBcontrol(se = FALSE),
    silent = TRUE
  )

  expect_equal(fit$tmb_data$n_trials, rep(10, nrow(data)))
  draws <- as.numeric(simulate(fit, nsim = 1L, seed = 1212L))
  expect_length(draws, nrow(data))
  expect_true(all(draws %in% 0:10))
  expect_gt(max(draws), 1)
  expect_lt(abs(mean(draws) - 5), 0.5)
})
