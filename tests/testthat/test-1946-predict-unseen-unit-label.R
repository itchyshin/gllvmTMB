test_that("#1946 predict(newdata) with unseen unit levels", {
  set.seed(1126)
  sim <- simulate_unit_trait(
    n_units = 20L,
    n_obs_per_unit = 1L,
    n_traits = 2L,
    Lambda_B = matrix(c(0.7, 0.4), ncol = 1L),
    psi_B = c(0.2, 0.2),
    seed = 1126L
  )
  dat <- sim$data
  colnames(dat)[colnames(dat) == "unit"] <- "site"
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L),
    data = dat,
    family = gaussian(),
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  newdata <- data.frame(
    site = c("NEW1", "NEW2"),
    trait = c("trait_1", "trait_2"),
    stringsAsFactors = FALSE
  )
  pred <- suppressWarnings(
    predict(fit, newdata = newdata, type = "link")
  )
  pred_fx <- predict(fit, newdata = newdata, type = "link", re_form = ~0)
  expect_equal(as.character(pred$site), c("NEW1", "NEW2"))
  expect_equal(max(abs(pred$est - pred_fx$est)), 0)
})