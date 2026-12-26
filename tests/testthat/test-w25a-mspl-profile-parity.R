# Exercise the profile contract without fitting a model or compiling a tape.
.w25a_mspl_fit <- function() {
  tape <- function(id) {
    env <- new.env(parent = emptyenv())
    env$data <- list(estimator_id = id)
    list(env = env, fn = function(x) sum(x^2) / 2, gr = function(x) x)
  }
  list(
    estimator = "mspl", family = stats::binomial(),
    opt = list(par = c(b_fix = 0, theta = 0), objective = 0),
    tmb_obj = tape(1L), mspl = list(unpenalized_tmb_obj = tape(2L))
  )
}

test_that("MSPL selectors are scalar and agree even when both are supplied", {
  resolve <- gllvmTMB:::.gllvmTMB_mspl_resolve_profile_selector
  a <- list(objective = "penalised", tape = "Q_P")
  b <- list(objective = "unpenalized", tape = "Q_0")
  expect_identical(resolve(), a)
  expect_identical(resolve(c("penalised", "unpenalized"), NULL, FALSE), a)
  expect_identical(resolve(tape = "Q_0"), b)
  expect_identical(resolve("unpenalized"), b)
  expect_identical(resolve("penalised", "Q_P"), a)
  expect_identical(resolve("unpenalized", "Q_0"), b)
  expect_error(resolve("penalised", "Q_0"), "omit", class = "gllvmTMB_mspl_profile_objective")
  expect_error(resolve("unpenalized", "Q_P"), class = "gllvmTMB_mspl_profile_objective")
  for (bad in list(NULL, character(), NA_character_, 1, "pen", c("penalised", "unpenalized"))) {
    expect_error(resolve(bad), class = "gllvmTMB_mspl_profile_objective")
    expect_error(resolve(bad, "Q_P"), class = "gllvmTMB_mspl_profile_objective")
  }
  for (bad in list(character(), NA_character_, 1, "Q", c("Q_P", "Q_0"))) {
    expect_error(resolve(tape = bad), "Choose", class = "gllvmTMB_mspl_profile_tape")
  }
  expect_error(resolve("penalised", "Q_0", NA), class = "gllvmTMB_mspl_profile_objective")
})

test_that("MSPL rejects invalid probabilities, distances and integer controls", {
  profile <- gllvmTMB:::.gllvmTMB_mspl_profile_feasibility
  fit <- .w25a_mspl_fit()
  common <- list(NULL, numeric(), TRUE, "1", NA_real_, NaN, Inf, -Inf,
                 c(1, 2), matrix(1), -1)
  for (arg in c("level", "step", "bracket_tolerance", "which", "max_steps",
                "refinement_steps", "max_widen_rounds")) {
    bad <- common
    if (arg == "level") bad <- c(bad, list(1, 1.1))
    if (!arg %in% c("refinement_steps", "max_widen_rounds")) bad <- c(bad, list(0))
    if (arg %in% c("which", "max_steps", "refinement_steps", "max_widen_rounds")) {
      bad <- c(bad, list(1.5, .Machine$integer.max + 1))
    }
    cls <- if (arg == "which") "gllvmTMB_mspl_profile_target" else "gllvmTMB_mspl_profile_grid"
    for (value in bad) {
      args <- c(list(fit = fit), stats::setNames(list(value), arg))
      expect_error(do.call(profile, args), class = cls)
    }
  }
  for (idx in 2:3) {
    expect_error(profile(fit, which = idx), class = "gllvmTMB_mspl_profile_target")
  }
  names(fit$opt$par) <- NULL
  expect_error(profile(fit), class = "gllvmTMB_mspl_profile_target")
})

test_that("MSPL validates the fit and the selected objective before walking", {
  profile <- gllvmTMB:::.gllvmTMB_mspl_profile_feasibility
  fit <- .w25a_mspl_fit()
  expect_error(profile(list()), class = "gllvmTMB_mspl_profile_input")
  fit$family <- stats::gaussian()
  expect_error(profile(fit), class = "gllvmTMB_mspl_profile_family")
  fit <- .w25a_mspl_fit()
  expect_error(profile(fit, objective = "invalid", tape = "Q_P"),
               class = "gllvmTMB_mspl_profile_objective")
  fit$opt$par[2] <- Inf
  expect_error(profile(fit, tape = "Q_0"), class = "gllvmTMB_mspl_profile_input")
  fit <- .w25a_mspl_fit()
  fit$opt$objective <- NaN
  expect_error(profile(fit), class = "gllvmTMB_mspl_profile_input")
  fit$tmb_obj$env$data$estimator_id <- 1.5
  expect_error(profile(fit, tape = "Q_0"), class = "gllvmTMB_mspl_profile_objective")
  fit <- .w25a_mspl_fit()
  fit$mspl$unpenalized_tmb_obj$fn <- function(x) c(1, 2)
  expect_error(profile(fit, tape = "Q_0"), class = "gllvmTMB_mspl_profile_objective")
  fit$mspl$unpenalized_tmb_obj$fn <- function(x) Inf
  expect_error(profile(fit, tape = "Q_0"), class = "gllvmTMB_mspl_profile_objective")
  fit$mspl$unpenalized_tmb_obj$fn <- function(x) 0
  expect_error(profile(fit, tape = "Q_0", step = .Machine$double.xmax, max_steps = 2),
               class = "gllvmTMB_mspl_profile_grid")
})

test_that("MSPL diagnostics retain truncated probes and reject corrupted crossings", {
  profile <- gllvmTMB:::.gllvmTMB_mspl_profile_feasibility
  diagnostic <- gllvmTMB:::.gllvmTMB_mspl_profile_threshold_diagnostic
  fit <- .w25a_mspl_fit()
  short <- profile(fit, which = 1, tape = "Q_0", max_steps = 1,
                   refinement_steps = 0, max_widen_rounds = 0)
  expect_identical(short$lower_status, "truncated")
  expect_true(is.na(diagnostic(short)$diagnostic_lower))
  probe <- profile(fit, tape = "Q_0", level = 0.9, step = 1,
                   max_steps = 2, refinement_steps = 16, bracket_tolerance = 1e-4)
  result <- diagnostic(probe)
  expect_equal(result$threshold, stats::qchisq(0.9, 1) / 2)
  expect_lt(abs(result$diagnostic_upper - stats::qnorm(0.95)), 1e-4)
  expect_false(result$calibrated)
  expect_identical(result$public_confint, "refused")
  changes <- list(threshold = Inf, mle = NaN, tape = "Q_P", objective = "penalised",
                  reference_is_maximum = TRUE, lower_endpoint = NA_real_,
                  upper_bracket = c(0, Inf), trace = NULL)
  for (field in names(changes)) {
    bad <- probe
    bad[[field]] <- changes[[field]]
    expect_error(diagnostic(bad), class = "gllvmTMB_mspl_profile_threshold_input")
  }
})

test_that("MSPL maps distinguish pinned and tied coordinates from invalid codes", {
  design <- gllvmTMB:::.gllvmTMB_mspl_fixed_design
  representatives <- gllvmTMB:::.gllvmTMB_mspl_tau_representatives
  X <- diag(3)
  map <- factor(c(1, 1, NA))
  expect_equal(design(X, map)$X, matrix(c(1, 1, 0), 3))
  expect_identical(representatives(1:3, map), 0L)
  for (bad in list(c(1, 0), c(1, -1), c(1, Inf), c(1, NaN), c(1, 1.5),
                   c(1, 3), c("1", "2"), 1L)) {
    expect_error(design(diag(2), bad), class = "gllvmTMB_mspl_internal_map")
    expect_error(representatives(1:2, bad), class = "gllvmTMB_mspl_internal_map")
  }
  expect_error(design(matrix(numeric(), 0, 1)), class = "gllvmTMB_mspl_unsupported")
  expect_error(design(X, rep(NA, 3)), class = "gllvmTMB_mspl_unsupported")
  expect_error(representatives(1:2, c(NA, NA)), class = "gllvmTMB_mspl_internal_surface")
})

test_that("MSPL numeric helpers reject nonfinite data and precision recycling", {
  weight <- gllvmTMB:::.gllvmTMB_mspl_beta_jeffreys_weight
  r0 <- gllvmTMB:::.gllvmTMB_mspl_spde_r0
  expect_equal(weight(0:2, 2), weight(0:2, rep(2, 3)))
  expect_equal(r0(list(loc_xy = rbind(c(0, 0), c(0, 0), c(0, 2)))), 1)
  for (bad in list(NA_real_, NaN, Inf, -Inf)) {
    expect_error(weight(c(1, bad), 2), class = "gllvmTMB_mspl_unsupported")
    expect_error(weight(1, bad), class = "gllvmTMB_mspl_unsupported")
    expect_error(r0(list(loc_xy = diag(c(1, bad)))), class = "gllvmTMB_mspl_unsupported")
    expect_error(gllvmTMB:::.gllvmTMB_mspl_fixed_design(matrix(bad)),
                 class = "gllvmTMB_mspl_unsupported")
    expect_error(gllvmTMB:::.gllvmTMB_mspl_tau_representatives(c(0, bad)),
                 class = "gllvmTMB_mspl_internal_surface")
  }
  for (phi in list(0, -1, "1", numeric(), 1:2)) {
    expect_error(weight(0:2, phi), "Supply", class = "gllvmTMB_mspl_unsupported")
  }
  expect_error(weight(1000, 2), class = "gllvmTMB_mspl_unsupported")
  expect_error(r0(42), class = "gllvmTMB_mspl_internal_surface")
})

test_that("MSPL inference remains refused by class or estimator", {
  check <- gllvmTMB:::.gllvmTMB_mspl_assert_inference
  for (fit in list(structure(list(), class = "gllvmTMB_mspl"), list(estimator = "MsPl"))) {
    expect_error(check(fit, "confint"), "extractors",
                 class = "gllvmTMB_mspl_inference_unsupported")
  }
  expect_invisible(check(list(estimator = "ml"), "confint"))
})
