## Issue #1831: every fit reports `convergence_status` and `boundary_params`,
## and the remaining boundary screens feed that status.

.conv_1831_fixture <- function(
  gradient = 0,
  convergence = 0L,
  objective = 1,
  pd_hessian = TRUE,
  boundary_flags = character(),
  report = list(),
  tmb_data = list(),
  temporal = NULL
) {
  par <- c(theta = 0)
  structure(list(
    opt = list(
      convergence = convergence,
      objective = objective,
      par = par,
      iterations = 10L,
      message = ""
    ),
    tmb_obj = list(
      par = par,
      gr = function(p) setNames(rep(gradient, length(p)), names(p))
    ),
    sd_report = list(pdHess = pd_hessian),
    aghq = list(ridge_tau = Inf),
    report = report,
    use = list(),
    tmb_data = tmb_data,
    temporal = temporal,
    mock_boundary_flags = boundary_flags,
    X_fix_names = character()
  ), class = c("gllvmTMB_multi", "gllvmTMB"))
}

test_that("sigma_eps, zi, and AR1 limits are boundary_params, not restart flags", {
  testthat::local_mocked_bindings(
    .gllvmTMB_boundary_flags = function(object, ...) object$mock_boundary_flags,
    .package = "gllvmTMB"
  )

  sigma <- .conv_1831_fixture(report = list(sigma_eps = 1e-8))
  sigma_health <- gllvmTMB:::.gllvmTMB_build_fit_health(sigma)
  expect_identical(sigma_health$boundary_params$name, "sigma_eps")
  expect_identical(sigma_health$boundary_params$kind, "dispersion")
  expect_identical(sigma_health$convergence_status, "boundary")
  expect_length(sigma_health$boundary_flags, 0L)

  zi <- .conv_1831_fixture(
    report = list(zi = c(0, 0.002)),
    tmb_data = list(family_id_vec = 17L, trait_id = 0L)
  )
  zi_health <- gllvmTMB:::.gllvmTMB_build_fit_health(zi)
  expect_true("zi_trait_1" %in% zi_health$boundary_params$name)
  expect_identical(zi_health$convergence_status, "boundary")
  expect_length(zi_health$boundary_flags, 0L)

  ar1 <- .conv_1831_fixture(
    report = list(phi_temporal = 0.999, temporal_sd = 0.4),
    temporal = list(structure = "ar1")
  )
  ar1_health <- gllvmTMB:::.gllvmTMB_build_fit_health(ar1)
  expect_identical(ar1_health$boundary_params$name, "phi_temporal")
  expect_identical(ar1_health$convergence_status, "boundary")
  expect_length(ar1_health$boundary_flags, 0L)

  ou <- .conv_1831_fixture(
    report = list(phi_temporal = 0.999, temporal_sd = 0.4),
    temporal = list(structure = "ou")
  )
  ou_health <- gllvmTMB:::.gllvmTMB_build_fit_health(ou)
  expect_false("phi_temporal" %in% ou_health$boundary_params$name)
  expect_identical(ou_health$convergence_status, "converged")
})

test_that("record_fit_convergence copies the issue fields onto the fit", {
  testthat::local_mocked_bindings(
    .gllvmTMB_boundary_flags = function(object, ...) object$mock_boundary_flags,
    .package = "gllvmTMB"
  )
  fit <- .conv_1831_fixture(boundary_flags = "near_zero_sd_B")
  out <- gllvmTMB:::.gllvmTMB_record_fit_convergence(fit)

  expect_identical(out$convergence_status, "boundary")
  expect_false(out$converged)
  expect_identical(out$boundary_params, out$fit_health$boundary_params)
  expect_identical(out$pd_hessian, out$fit_health$pd_hessian)
  expect_equal(out$max_gradient, out$fit_health$max_gradient)
  expect_true("sd_B" %in% out$boundary_params$name)
})

test_that("sync refreshes top-level fields after fit_health is rebuilt", {
  fit <- list(
    convergence_status = "converged",
    converged = TRUE,
    fit_health = list(
      convergence_status = "degenerate",
      converged = FALSE,
      boundary_params = data.frame(
        name = character(), kind = character(), stringsAsFactors = FALSE
      ),
      pd_hessian = FALSE,
      max_gradient = 1e-8
    )
  )
  out <- gllvmTMB:::.gllvmTMB_sync_convergence_fields(fit)
  expect_identical(out$convergence_status, "degenerate")
  expect_false(out$converged)
  expect_false(out$pd_hessian)
})

test_that("Julia and VA fits carry convergence_status and boundary_params", {
  julia <- gllvmTMB:::.gllvm_julia_attach_convergence(list(converged = TRUE))
  expect_identical(julia$convergence_status, "converged")
  expect_identical(names(julia$boundary_params), c("name", "kind"))
  expect_equal(nrow(julia$boundary_params), 0L)

  julia_bad <- gllvmTMB:::.gllvm_julia_attach_convergence(list(converged = FALSE))
  expect_identical(julia_bad$convergence_status, "not_converged")

  julia_kept <- gllvmTMB:::.gllvm_julia_attach_convergence(list(
    converged = TRUE,
    convergence_status = "boundary",
    boundary_params = data.frame(
      name = "sd_B", kind = "sd", stringsAsFactors = FALSE
    )
  ))
  expect_identical(julia_kept$convergence_status, "boundary")
  expect_identical(julia_kept$boundary_params$name, "sd_B")

  va <- gllvmTMB:::.va_route_build_fit(
    list(status = "healthy", diagnostics = list(max_abs_gradient = 1e-6)),
    call = quote(dummy_call()), q = 1L, p = 2L, n = 8L,
    eval_method = "jj", family = "binomial", link = "logit"
  )
  expect_identical(va$convergence_status, "converged")
  expect_true(va$converged)
  expect_equal(nrow(va$boundary_params), 0L)
  expect_equal(va$max_gradient, 1e-6)
})

test_that("a native fit reports the issue fields on print and summary", {
  skip_on_cran()
  withr::local_options(
    gllvmTMB.quiet_grammar_notes = TRUE,
    lifecycle_verbosity = "quiet"
  )
  set.seed(1)
  n <- 40L
  df <- expand.grid(
    unit = factor(paste0("u", seq_len(n))),
    trait = factor(paste0("t", 1:3))
  )
  z <- stats::rnorm(n)
  df$value <- 0.8 * z[as.integer(df$unit)] *
    c(1, 0.7, 0.5)[as.integer(df$trait)] +
    stats::rnorm(nrow(df))
  fit <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df, unit = "unit", trait = "trait", family = gaussian()
  )))

  expect_identical(fit$convergence_status, fit$fit_health$convergence_status)
  expect_identical(fit$converged, fit$fit_health$converged)
  expect_identical(fit$boundary_params, fit$fit_health$boundary_params)
  expect_identical(fit$pd_hessian, fit$fit_health$pd_hessian)
  expect_equal(fit$max_gradient, fit$fit_health$max_gradient)

  printed <- paste(capture.output(print(fit)), collapse = "\n")
  expect_match(printed, "convergence_status = ")
  summarised <- paste(capture.output(summary(fit)), collapse = "\n")
  expect_match(summarised, "convergence_status = ")

  chk <- check_gllvmTMB(fit)
  expect_identical(
    as.character(chk$value[chk$component == "convergence_status"]),
    fit$convergence_status
  )
})

test_that("standard_errors() keeps top-level convergence fields aligned", {
  skip_on_cran()
  dat <- data.frame(
    obs_id = factor(seq_len(40L)),
    trait = factor(rep(c("a", "b"), 20L)),
    value = rep(c(1, 2), 20L) + stats::rnorm(40L, 0, 0.3)
  )
  lazy <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait,
    data = dat, family = gaussian(), unit = "obs_id",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  refreshed <- standard_errors(lazy)
  expect_identical(
    refreshed$convergence_status,
    refreshed$fit_health$convergence_status
  )
  expect_identical(refreshed$converged, refreshed$fit_health$converged)
  expect_identical(refreshed$pd_hessian, refreshed$fit_health$pd_hessian)
  expect_identical(
    refreshed$boundary_params,
    refreshed$fit_health$boundary_params
  )
})
