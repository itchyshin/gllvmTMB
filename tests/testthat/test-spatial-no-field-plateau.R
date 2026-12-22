test_that("Gaussian spatial fit health flags a no-field plateau", {
  skip_on_cran()
  dat <- read.csv(test_path("fixtures", "spatial-plateau.csv"))
  dat$site <- factor(dat$site)
  dat$trait <- factor(dat$trait)
  mesh <- make_mesh(dat, c("x", "y"), cutoff = 0.1)
  form <- value ~ 0 + trait + spatial_indep(0 + trait | coords)
  fit_model <- function(data, start = NULL) {
    gllvmTMB(
      form, data = data, unit = "site", mesh = mesh, family = gaussian(),
      control = gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L,
                                start_from = start)
    )
  }

  ordinary <- fit_model(dat)
  warm <- fit_model(dat, start = ordinary)
  dat$value <- dat$value * 10000
  scaled <- fit_model(dat)

  expect_identical(ordinary$convergence_status, "converged")
  expect_identical(warm$convergence_status, "converged")
  expect_identical(scaled$opt$convergence, 0L)
  expect_true(scaled$fit_health$optimizer_converged)
  expect_true(scaled$fit_health$spatial_no_field_plateau)
  expect_identical(scaled$convergence_status, "not_converged")
  checks <- check_gllvmTMB(scaled)
  expect_identical(checks$status[checks$component == "spatial_no_field_plateau"], "FAIL")
})

test_that("the plateau guard needs unchanged coordinates and a matching likelihood", {
  start <- c(log_kappa_spde = 0, log_tau_spde = 0)
  nll <- -dnorm(2, mean = 2, sd = 1, log = TRUE)
  fit <- list(
    spatial_scale_start = start,
    spatial_scale_objective = nll,
    opt = list(par = c(b_fix = 1, start), objective = nll + 10),
    X_fix_names = "intercept",
    tmb_data = list(X_fix = matrix(1, 2, 1), is_y_observed = c(1L, 0L),
                    y = c(2, 99), offset_vec = c(1, 0)),
    report = list(sigma_eps = 1)
  )
  expect_true(.gllvmTMB_spatial_no_field_plateau(fit))

  moved <- fit
  moved$opt$par["log_tau_spde"] <- 0.01
  expect_false(.gllvmTMB_spatial_no_field_plateau(moved))

  fit$spatial_scale_objective <- nll + 0.01
  expect_false(.gllvmTMB_spatial_no_field_plateau(fit))
})
