test_that("G2n compiled unit preserves finite PA-cloglog objective derivatives", {
  skip_if_not_installed("TMB")
  scratch <- tempfile("g2n-cloglog-unit-")
  dir.create(scratch)
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  fixture_dir <- test_path("fixtures")
  header <- gllvmTMB_pkg_file("src", "gllvmTMB_cloglog.h")
  file.copy(c(file.path(fixture_dir, "gllvmTMB_cloglog_tail.cpp"), header), scratch)
  cpp <- file.path(scratch, "gllvmTMB_cloglog_tail.cpp")
  expect_equal(.compile_tmb_fixture(cpp), 0L)
  dll <- TMB::dynlib(file.path(scratch, "gllvmTMB_cloglog_tail"))
  dyn.load(dll)
  on.exit(.unload_tmb_fixture(dll, environment()), add = TRUE)

  obj <- TMB::MakeADFun(
    data = list(y = c(1, 2, 2), n_trials = rep(3, 3)),
    parameters = list(eta = c(-40, 0, 40)),
    DLL = "gllvmTMB_cloglog_tail", silent = TRUE
  )
  raw_par <- obj$par
  names(raw_par) <- c("b_fix", "theta_rr_B", "theta_diag_B")
  raw_objective <- obj$fn(raw_par)
  raw_gradient <- obj$gr(raw_par)
  covariance <- diag(c(0.05, 0.04, 0.03))
  dimnames(covariance) <- list(names(raw_par), names(raw_par))
  candidate_par <- gllvmTMB:::.gllvmTMB_isdm_covariance_newton_candidate(
    raw_par, as.numeric(raw_gradient), covariance
  )
  candidate_objective <- obj$fn(candidate_par)
  candidate_gradient <- obj$gr(candidate_par)

  expect_true(is.finite(raw_objective))
  expect_true(all(is.finite(raw_gradient)))
  expect_true(is.finite(candidate_objective))
  expect_true(all(is.finite(candidate_gradient)))
  expect_true(all(is.finite(obj$he(obj$par))))

  eta <- c(-20.01, -20, -19.97, -5.00001, -5, -4.99999)
  transition <- TMB::MakeADFun(
    data = list(y = rep(1, length(eta)), n_trials = rep(1, length(eta))),
    parameters = list(eta = eta), DLL = "gllvmTMB_cloglog_tail", silent = TRUE
  )
  rate <- exp(eta)
  score <- 1 - rate / 2 + rate^2 / 12 - rate^4 / 720 + rate^6 / 30240
  weight <- rate / 2 - rate^2 / 6 + rate^4 / 180 - rate^6 / 5040
  observed <- diag(transition$he(transition$par))
  expect_equal(-transition$fn(transition$par), sum(log(-expm1(-rate))), tolerance = 1e-12)
  expect_equal(-as.numeric(transition$gr(transition$par)), score, tolerance = 1e-12)
  expect_true(all(observed > 0))
  expect_lt(max(abs(observed / weight - 1)), 1e-8)

  ## This is a compiled, no-optimizer Case-B candidate/provenance unit: the
  ## production covariance-Newton helper receives an explicit SPD covariance,
  ## and the compiled cloglog objective supplies raw/candidate gradients.
  record <- gllvmTMB:::.gllvmTMB_isdm_polish_record(
    eligible = TRUE, attempted = TRUE, accepted = FALSE,
    raw_parameter_vector = raw_par, candidate_parameter_vector = candidate_par,
    raw_convergence = 0L,
    raw_objective = raw_objective, candidate_objective = candidate_objective,
    raw_gradient = raw_gradient, candidate_gradient = candidate_gradient,
    raw_pd_hessian = TRUE, candidate_pd_hessian = TRUE,
    raw_boundary_flags = "near_zero_sd_B",
    candidate_boundary_flags = "near_zero_sd_B",
    boundary_diag_indices = 1L, candidate_boundary_diag_indices = 1L,
    parameter_names = c("b_fix", "theta_rr_B", "theta_diag_B"),
    map_identical = TRUE, candidate_method = "covariance_newton",
    candidate_attempts = list(
      covariance_newton = list(
        method = "covariance_newton", covariance = covariance, accepted = FALSE
      )
    )
  )
  expect_identical(record$candidate_method, "covariance_newton")
  expect_equal(record$raw$gradient, as.numeric(raw_gradient))
  expect_equal(record$candidate$gradient, as.numeric(candidate_gradient))
})
