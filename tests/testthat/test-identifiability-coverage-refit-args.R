ci_study_refit_fixture <- function() {
  structure(list(
    formula = y ~ 0 + trait + x,
    covstructs = list(),
    data = data.frame(
      y = 1:4,
      x = c(-1, 1, -1, 1),
      trait = factor(rep(c("a", "b"), 2L)),
      unit = factor(rep(1:2, each = 2L)),
      block = factor(c(1, 2, 2, 1))
    ),
    trait_col = "trait",
    unit_col = "unit",
    unit_obs_col = "site_species",
    cluster_col = "species",
    cluster2_col = "block",
    family = stats::gaussian(),
    REML = TRUE,
    Xcoef_fixed = list(has_fixed = TRUE, terms = "x"),
    offset = c(0.1, -0.2, 0.3, -0.4),
    control = gllvmTMBcontrol(
      se = FALSE, loading_ridge = 2, n_init = 3L,
      optimizer = "optim", optArgs = list(method = "BFGS")
    ),
    tmb_data = list(family_id_vec = rep(0L, 4L)),
    use = list(),
    opt = list(convergence = 0L, par = c(b_fix = 0.5)),
    report = list(),
    sd_report = list(pdHess = TRUE, cov.fixed = diag(2L))
  ), class = "gllvmTMB_multi")
}

test_that("both studies forward canonical refit settings and request SEs", {
  fit <- ci_study_refit_fixture()
  canonical <- .bootstrap_refit_args
  expected <- canonical(fit, "check_identifiability")
  expect_false(expected$control$se)
  expected_control <- expected$control
  expected_control$se <- TRUE
  seen <- list()
  callers <- character()
  simulated <- matrix(as.numeric(11:18), nrow = 4L)

  with_mocked_bindings(
    .bootstrap_refit_args = function(fit, caller, ...) {
      callers <<- c(callers, caller)
      args <- canonical(fit, caller, ...)
      ## Exercise passthrough of an additional canonical argument without
      ## coupling the diagnostics to the helper's offset storage convention.
      args$offset <- fit$offset
      args
    },
    simulate.gllvmTMB_multi = function(object, nsim, ...) {
      simulated[, seq_len(nsim), drop = FALSE]
    },
    profile_targets = function(...) {
      data.frame(parm = "beta", transformation = "identity", estimate = 0.5)
    },
    gllvmTMB = function(...) {
      args <- list(...)
      seen[[length(seen) + 1L]] <<- args
      refit <- fit
      if (!isTRUE(args$control$se)) refit$sd_report <- NULL
      refit
    },
    confint.gllvmTMB_multi = function(object, parm, ...) {
      if (is.null(object$sd_report)) stop("Missing refit sd_report")
      matrix(c(0, 1), nrow = 1L, dimnames = list(parm, NULL))
    },
    .package = "gllvmTMB",
    {
      ident <- check_identifiability(fit, sim_reps = 2L, verbose = FALSE)
      coverage <- coverage_study(
        fit, n_reps = 2L, methods = "wald", progress = FALSE
      )
    }
  )

  expect_identical(callers, c("check_identifiability", "coverage_study"))
  expect_length(seen, 4L)
  for (i in seq_along(seen)) {
    args <- seen[[i]]
    expect_identical(args$cluster2, "block")
    expect_identical(args$Xcoef_fixed, c(x = 0))
    expect_identical(args$offset, fit$offset)
    expect_identical(args$control, expected_control)
    expect_true(args$control$se)
    expect_false(args$control$laplace_auto_refit)
    expect_identical(args$control$loading_ridge, 2)
    expect_identical(args$control$n_init, 3L)
    expect_identical(args$control$optimizer, "optim")
    expect_identical(args$control$optArgs$method, "BFGS")
    expect_true(args$REML)
    expect_true(args$silent)
    expect_false(any(c("cluster", "unit_obs", "weights", "missing") %in% names(args)))
    expect_identical(anyDuplicated(names(args)), 0L)
    expect_identical(args$data$y, simulated[, (i - 1L) %% 2L + 1L])
    expect_identical(args$data$x, fit$data$x)
    expect_identical(args$formula[[2L]], as.name("y"))
  }
  expect_false(fit$control$se)
  expect_false(canonical(fit, "check_identifiability")$control$se)
  expect_identical(ident$n_converged, 2L)
  expect_true(all(ident$hessian$pdHess))
  expect_equal(ident$hessian$min_eig, c(1, 1))
  expect_identical(coverage$n_failed_refits, 0L)
  expect_equal(nrow(coverage$intervals), 2L)
  expect_true(all(coverage$intervals$covered))
})

test_that("study refits retain the original mixed-family specification", {
  fit <- ci_study_refit_fixture()
  fit$family_input <- structure(
    list(a = stats::gaussian(), b = stats::binomial()),
    family_var = "trait"
  )
  fit$tmb_data$family_id_vec <- c(0L, 1L, 0L, 1L)
  fit$tmb_data$n_trials <- c(1, 4, 1, 6)
  response <- .bootstrap_response_setup(fit)
  y <- c(-0.5, 2, 0.25, 4)

  for (caller in c("check_identifiability", "coverage_study")) {
    canonical <- .bootstrap_refit_args(fit, caller)
    args <- .ci_refit_call_args(canonical, response, y)
    keep <- setdiff(
      names(canonical), c("control", "formula", "data", "weights", "missing")
    )
    expect_identical(args[keep], canonical[keep])
    expect_identical(args$family, fit$family_input)
    expect_identical(attr(args$family, "family_var"), "trait")
    expect_identical(args$data$y, y)
    expect_identical(args$data$trait, fit$data$trait)
    expect_identical(args$weights, response$weights)
    expect_identical(args$missing, response$missing)
    expect_true(args$control$se)
    expect_false(canonical$control$se)
  }
})

test_that("study refit preparation retains single-row data dimensions", {
  fit <- ci_study_refit_fixture()
  fit$data <- fit$data[2L, , drop = FALSE]
  fit$offset <- fit$offset[2L]
  fit$tmb_data$family_id_vec <- 0L
  response <- .bootstrap_response_setup(fit)
  refit_args <- .bootstrap_refit_args(fit, "check_identifiability")
  args <- .ci_refit_call_args(refit_args, response, 0)

  expect_s3_class(args$data, "data.frame")
  expect_identical(nrow(args$data), 1L)
  expect_identical(args$data$y, 0)
  expect_identical(args$data$x, fit$data$x)
  expect_identical(args$data$trait, fit$data$trait)
  expect_identical(args$data$unit, fit$data$unit)
  expect_identical(args$data$block, fit$data$block)
  expect_identical(fit$data$y, 2L)
  expect_true(args$control$se)
  expect_false(refit_args$control$se)
})

test_that("study refit preparation retains response-specific inputs", {
  fit <- ci_study_refit_fixture()
  fit$tmb_data$family_id_vec <- rep(1L, 4L)
  fit$tmb_data$n_trials <- c(3, 4, 5, 6)
  fit$tmb_data$is_y_observed <- c(1L, 0L, 1L, 1L)
  response <- .bootstrap_response_setup(fit)
  refit_args <- .bootstrap_refit_args(fit, "coverage_study")
  args <- .ci_refit_call_args(refit_args, response, c(1, 2, 3, 4))

  expect_identical(args$weights, fit$tmb_data$n_trials)
  expect_identical(args$missing, response$missing)
  expect_false(is.null(args$missing))
  expect_identical(args$data$y, c(1, NA_real_, 3, 4))
  expect_identical(fit$data$y, 1:4)
  expect_false(refit_args$control$se)
  expect_true(args$control$se)
})

test_that("unsupported study refits fail before simulation or refitting", {
  fit <- ci_study_refit_fixture()
  fit$use$equalto <- TRUE
  simulated <- FALSE
  refitted <- FALSE
  targets_resolved <- FALSE

  with_mocked_bindings(
    simulate.gllvmTMB_multi = function(...) {
      simulated <<- TRUE
      stop("Simulation must not run")
    },
    profile_targets = function(...) {
      targets_resolved <<- TRUE
      stop("Target resolution must not run")
    },
    gllvmTMB = function(...) {
      refitted <<- TRUE
      stop("Refitting must not run")
    },
    .package = "gllvmTMB",
    {
      expect_error(
        check_identifiability(fit, sim_reps = 2L, verbose = FALSE),
        "check_identifiability",
        class = "gllvmTMB_bootstrap_refit_unsupported"
      )
      expect_error(
        coverage_study(fit, n_reps = 2L, methods = "wald", progress = FALSE),
        "coverage_study",
        class = "gllvmTMB_bootstrap_refit_unsupported"
      )
      expect_error(
        .ci_refit_one(fit, fit$data$y, list()),
        "meta_V",
        class = "gllvmTMB_bootstrap_refit_unsupported"
      )
      fit$use$equalto <- FALSE
      fit$missing_data <- list(predictors = "x")
      expect_error(
        check_identifiability(fit, sim_reps = 2L, verbose = FALSE),
        class = "gllvmTMB_bootstrap_refit_unsupported"
      )
      expect_error(
        coverage_study(fit, n_reps = 2L, progress = FALSE),
        class = "gllvmTMB_bootstrap_refit_unsupported"
      )
    }
  )

  expect_false(simulated)
  expect_false(refitted)
  expect_false(targets_resolved)
})

test_that("a positive-definite Hessian cannot override optimizer failure", {
  fit <- ci_study_refit_fixture()
  truth <- .ci_extract_truth(fit)
  refit <- fit
  seen <- list()

  with_mocked_bindings(
    gllvmTMB = function(...) {
      seen[[length(seen) + 1L]] <<- list(...)
      refit
    },
    .package = "gllvmTMB",
    {
      ## Only integer zero satisfies the optimizer convergence contract.
      for (code in list(1L, 2L, NA_integer_, NULL, 0)) {
        refit$opt$convergence <- code
        result <- .ci_refit_one(fit, fit$data$y, truth)
        expect_false(result$converged)
        expect_true(result$hess$pdHess)
        expect_true(is.na(result$error))
      }
      refit$opt$convergence <- 0L
      refit$sd_report$pdHess <- FALSE
      result <- .ci_refit_one(fit, fit$data$y, truth)
      expect_true(result$converged)
      expect_false(result$hess$pdHess)
    }
  )

  expect_length(seen, 6L)
  for (args in seen) {
    expect_identical(args$cluster2, fit$cluster2_col)
    expect_identical(args$Xcoef_fixed, c(x = 0))
    expect_true(args$control$se)
    expect_identical(args$control$n_init, fit$control$n_init)
  }
})

test_that("non-converged replicas are excluded from identifiability recovery", {
  fit <- ci_study_refit_fixture()
  refit <- fit
  refit$opt$convergence <- 1L
  refit$sd_report$pdHess <- TRUE

  with_mocked_bindings(
    simulate.gllvmTMB_multi = function(object, nsim, ...) {
      matrix(rep(object$data$y, nsim), ncol = nsim)
    },
    gllvmTMB = function(...) refit,
    .package = "gllvmTMB",
    {
      result <- check_identifiability(fit, sim_reps = 2L, verbose = FALSE)
    }
  )

  expect_identical(result$n_converged, 0L)
  expect_true(all(result$hessian$pdHess))
  expect_equal(nrow(result$recovery), 0L)
  expect_true("converged_rate < 0.9" %in% result$flags)
})

test_that("Gaussian identifiability refits retain a pinned fixed effect", {
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE)
  withr::local_seed(1497)
  dat <- expand.grid(
    unit = factor(seq_len(16L)),
    trait = factor(letters[1:3])
  )
  z <- stats::rnorm(16L)
  dat$x <- stats::rnorm(nrow(dat))
  dat$y <- c(1.2, 0.9, -0.8)[as.integer(dat$trait)] *
    z[as.integer(dat$unit)] + stats::rnorm(nrow(dat), sd = 0.35)
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    y ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
    data = dat, family = stats::gaussian(), trait = "trait", unit = "unit",
    Xcoef_fixed = c(x = 0),
    control = gllvmTMBcontrol(se = FALSE, loading_ridge = 1, n_init = 1L),
    silent = TRUE
  )))

  expect_identical(.bootstrap_refit_xcoef_fixed(fit), c(x = 0))
  result <- check_identifiability(
    fit, sim_reps = 2L, seed = 1498L, tier = "B", verbose = FALSE
  )
  expect_s3_class(result, "gllvmTMB_identifiability")
  expect_identical(result$n_reps, 2L)
  expect_gt(result$n_converged, 0L)
  expect_equal(nrow(result$hessian), 2L)
  expect_true(any(is.finite(result$hessian$max_eig)))
  expect_gt(nrow(result$recovery), 0L)
  expect_false(fit$control$se)
})
