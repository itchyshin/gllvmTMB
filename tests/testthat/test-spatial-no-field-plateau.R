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

test_that("the plateau check covers a shared variance and the default restarts", {
  skip_on_cran()
  dat <- read.csv(test_path("fixtures", "spatial-plateau.csv"))
  dat$site <- factor(dat$site)
  dat$trait <- factor(dat$trait)
  mesh <- make_mesh(dat, c("x", "y"), cutoff = 0.1)
  scaled <- transform(dat, value = value * 10000)
  separate <- value ~ 0 + trait + spatial_indep(0 + trait | coords)
  shared <- value ~ 0 + trait + spatial_indep(0 + trait | coords, common = TRUE)
  fit_model <- function(form, data, ...) {
    gllvmTMB(form, data = data, unit = "site", mesh = mesh, family = gaussian(),
             control = gllvmTMBcontrol(se = FALSE, aghq = FALSE, ...))
  }

  expect_identical(fit_model(shared, dat, n_init = 1L)$convergence_status, "converged")
  tied <- fit_model(shared, scaled, n_init = 1L)
  expect_length(tied$spatial_scale_start, 2L)
  expect_identical(tied$convergence_status, "not_converged")
  expect_true(tied$fit_health$spatial_no_field_plateau)

  # Default control: three starts, two of them jittered.
  restarted <- fit_model(separate, scaled)
  expect_identical(restarted$convergence_status, "not_converged")
  expect_true(restarted$fit_health$spatial_no_field_plateau)

  # Supply scales of -0.5 so that a jittered restart can win. The check must
  # compare with the start of the selected restart, not with zero or -0.5.
  supplied <- restarted
  moved <- grep("_spde$", names(supplied$opt$par))
  supplied$opt$par[moved] <- -0.5
  supplied$tmb_params$log_kappa_spde[] <- -0.5
  supplied$tmb_params$log_tau_spde[] <- -0.5
  jittered <- fit_model(separate, scaled, start_from = supplied)
  final <- jittered$opt$par[grep("_spde$", names(jittered$opt$par))]
  expect_true(all(abs(final) > 0.01))
  expect_equal(jittered$spatial_scale_start, final, tolerance = 1e-4)
  expect_true(jittered$fit_health$spatial_no_field_plateau)
  expect_identical(jittered$convergence_status, "not_converged")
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

test_that("an accepted warm refit records the optimum it started from", {
  skip_on_cran()
  # A loose optimizer tolerance stops nlminb with a gradient above 0.01, which
  # triggers one internal warm refit. The recorded start of the spatial scales
  # must then be the coordinates of the fit that the refit began from.
  set.seed(1)
  n <- 16
  sites <- data.frame(site = factor(seq_len(n)), x = runif(n, 0, 3), y = runif(n, 0, 3))
  dat <- merge(sites, data.frame(trait = factor(paste0("t", 1:3))))
  dat <- dat[order(dat$site, dat$trait), ]
  dat$value <- 0.8 * (sin(dat$x) + cos(dat$y)) + rnorm(nrow(dat), sd = 0.3)
  mesh <- make_mesh(dat, c("x", "y"), cutoff = 0.1)
  fit_model <- function(continue) {
    control <- gllvmTMBcontrol(aghq = FALSE, n_init = 1L,
                               optArgs = list(control = list(rel.tol = 1e-2)))
    control$.internal_continuation <- continue
    gllvmTMB(value ~ 0 + trait + spatial_indep(0 + trait | coords),
             data = dat, unit = "site", mesh = mesh, family = gaussian(),
             control = control)
  }

  before <- fit_model(FALSE)
  refit <- fit_model(TRUE)
  expect_false(before$warm_restart_provenance$warm_restart_attempted)
  expect_true(refit$warm_restart_provenance$warm_restart_accepted)
  # The optimizer's own start is all zeros, so a stale record would show zeros.
  expect_true(all(before$spatial_scale_start == 0))
  expected <- .gllvmTMB_spatial_scale_coordinates(before$opt$par)
  expect_true(all(abs(expected) > 0.1))
  expect_equal(refit$spatial_scale_start, expected, tolerance = 1e-6)
})
