test_that("Gaussian CV refits use the same observed cells as the Julia fixture", {
  skip_on_cran()
  # GLLVModels.jl #1722, ae1c5a305726ca1d5115f410b08441229421dc2c,
  # test/test_cv.jl, no-X case. The fixture carries the Julia fold assignments.
  # At the data-generating parameters, Julia's observed-cell multivariate
  # normal log likelihood is exact and avoids comparing optimizer solutions.
  data <- utils::read.csv(testthat::test_path(
    "fixtures", "gllvmjl-parity", "1722-gaussian-masked-cv.csv"
  ))
  data$site <- factor(data$site)
  data$trait <- factor(data$trait)
  expect_identical(is.na(data$y), data$fold == 0L)
  loading <- data$loading[seq_len(nlevels(data$trait))]
  loading <- loading * sign(loading[1L])
  expected_loglik <- c(-40.20708432488822, -33.68171234509826)
  formula <- y ~ 0 + trait + latent(1 | site, d = 1, unique = FALSE)
  set.seed(1812)
  fit <- gllvmTMB(
    formula, data = data, trait = "trait", unit = "site", family = gaussian(),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), silent = TRUE
  )

  for (fold in seq_along(expected_loglik)) {
    holdout <- which(data$fold == fold)
    masked <- gllvmTMB:::.cv_mask_response(data, "y", holdout)
    corrupt <- data
    corrupt$y[holdout] <- 1e6
    expect_identical(
      gllvmTMB:::.cv_mask_response(corrupt, "y", holdout), masked
    )
    refit <- gllvmTMB:::.cv_do_refit(fit, formula, masked)
    expect_identical(
      as.integer(refit$tmb_data$is_y_observed), as.integer(!is.na(masked$y))
    )

    pars <- refit$tmb_params
    pars$b_fix[] <- 0
    pars$theta_rr_B[] <- loading
    pars$log_sigma_eps[] <- log(0.35)
    obj <- TMB::MakeADFun(
      refit$tmb_data, pars, map = refit$tmb_map, random = "z_B",
      DLL = "gllvmTMB", silent = TRUE
    )
    expect_lt(abs(-obj$fn(obj$par) - expected_loglik[fold]), 1e-8)
  }
})
