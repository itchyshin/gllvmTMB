test_that("model.frame() rebuilds the fixed-effect frame from fit$data (#1900)", {
  skip_on_cran()
  set.seed(1126)
  d <- gllvmTMB::simulate_site_trait(
    n_sites = 28,
    n_species = 1,
    n_traits = 3,
    mean_species_per_site = 1,
    n_predictors = 1,
    seed = 1126
  )$data
  ctrl <- gllvmTMBcontrol(loading_ridge = Inf)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + env_1 + indep(1 | site),
    data = d,
    unit = "site",
    family = gaussian(),
    control = ctrl
  )))
  expect_identical(fit$opt$convergence, 0L)
  mf <- stats::model.frame(fit)
  expect_s3_class(mf, "data.frame")
  expect_equal(nrow(mf), 84L)
  expect_equal(rownames(mf), rownames(stats::model.frame(fit$formula, data = fit$data)))
})