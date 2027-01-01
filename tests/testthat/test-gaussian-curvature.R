## Exact second derivatives in the Gaussian search (R/gaussian-curvature.R).

curvature_data <- function(p = 5L, n = 40L, K = 2L, seed = 1L, psi = TRUE) {
  withr::local_seed(seed)
  loadings <- matrix(rnorm(p * K, 0, 0.7), p)
  x <- matrix(rnorm(p * n), p)
  sd_e <- if (psi) seq(0.5, 1.2, length.out = p) else rep(0.8, p)
  y <- loadings %*% matrix(rnorm(K * n), K) + 0.3 * x +
    sd_e * matrix(rnorm(p * n), p)
  traits <- sprintf("t%02d", seq_len(p))
  units <- sprintf("u%03d", seq_len(n))
  data.frame(
    y = c(y), x = c(x), z = rep(rnorm(n), each = p),
    trait = factor(rep(traits, n), traits),
    unit = factor(rep(units, each = p), units)
  )
}

curvature_fit <- function(formula, data, ..., REML = FALSE) {
  suppressMessages(suppressWarnings(gllvmTMB(
    formula, data = data, trait = "trait", unit = "unit", REML = REML,
    control = gllvmTMBcontrol(se = FALSE, ...)
  )))
}

## The setup object a fit used, caught on its way to the optimiser.
curvature_spec <- function(formula, data, REML) {
  caught <- NULL
  local_mocked_bindings(.gllvmTMB_run_nlminb_curvature = function(args, spec) {
    caught <<- spec
    .gllvmTMB_run_nlminb(args)
  })
  fit <- curvature_fit(formula, data, REML = REML, n_init = 1L,
                       svd_start = FALSE)
  list(fit = fit, spec = caught)
}

test_that("gradient and Hessian match TMB for ML and REML, with and without Psi", {
  forms <- list(
    y ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
    y ~ 0 + trait + (0 + trait):z + latent(0 + trait | unit, d = 3, unique = FALSE),
    y ~ 0 + trait + latent(0 + trait | unit, d = 2),
    y ~ 0 + trait + x + z + latent(0 + trait | unit, d = 2, unique = FALSE)
  )
  data <- curvature_data()
  data <- data[withr::with_seed(3, sample(nrow(data))), ]
  for (form in forms) for (REML in c(FALSE, TRUE)) {
    got <- curvature_spec(form, data, REML)
    label <- paste(deparse(form, width.cutoff = 200), "REML", REML)
    expect_false(is.null(got$spec), label = label)
    obj <- got$fit$tmb_obj
    par <- got$fit$opt$par + 0.1 * sin(seq_along(got$fit$opt$par))
    own <- .gllvmTMB_gaussian_curvature(par, got$spec)
    expect_equal(own$gradient, as.vector(obj$gr(par)), tolerance = 1e-6,
                 label = label)
    h <- 1e-4
    numeric_hessian <- vapply(seq_along(par), function(j) {
      step <- replace(numeric(length(par)), j, h)
      as.vector(obj$gr(par + step) - obj$gr(par - step)) / (2 * h)
    }, numeric(length(par)))
    expect_equal(own$hessian, numeric_hessian, tolerance = 1e-5, label = label)
  }
})

test_that("the default search reaches the ordinary optimum in fewer steps", {
  data <- curvature_data(p = 8L, n = 100L)
  for (REML in c(FALSE, TRUE)) {
    form <- y ~ 0 + trait + x + latent(0 + trait | unit, d = 2)
    new <- curvature_fit(form, data, REML = REML)
    old <- curvature_fit(form, data, REML = REML, gaussian_hessian = FALSE)
    expect_identical(new$opt$gaussian_hessian, "used")
    expect_null(old$opt$gaussian_hessian)
    expect_identical(new$opt$convergence, 0L)
    expect_equal(new$opt$objective, old$opt$objective, tolerance = 1e-8)
    expect_equal(
      suppressMessages(extract_Sigma(new, level = "unit")$Sigma),
      suppressMessages(extract_Sigma(old, level = "unit")$Sigma),
      tolerance = 1e-3
    )
    expect_lt(sum(new$restart_history$iterations),
              sum(old$restart_history$iterations) / 2)
  }
})

test_that("terms shared by many traits do not break the fit", {
  ## qr() returns NaN for a matrix with this many equal columns.
  basis <- .gllvmTMB_unit_basis(cbind(matrix(1, 50, 30), 0, seq_len(50)))
  expect_equal(crossprod(basis), diag(2))
  data <- curvature_data(p = 30L, n = 50L, K = 1L)
  for (REML in c(FALSE, TRUE)) {
    form <- y ~ z + latent(0 + trait | unit, d = 1)
    new <- curvature_fit(form, data, REML = REML, n_init = 1L)
    old <- curvature_fit(form, data, REML = REML, n_init = 1L,
                         gaussian_hessian = FALSE)
    expect_identical(new$opt$gaussian_hessian, "used")
    expect_equal(new$opt$objective, old$opt$objective, tolerance = 1e-7)
  }
})

test_that("an error while preparing the curvature leaves the ordinary search", {
  local_mocked_bindings(.gllvmTMB_unit_basis = function(M) stop("no basis"))
  fit <- curvature_fit(y ~ 0 + trait + latent(0 + trait | unit, d = 1),
                       curvature_data())
  expect_null(fit$opt$gaussian_hessian)
  expect_identical(fit$opt$convergence, 0L)
})

test_that("models outside the covered set keep the ordinary search", {
  data <- curvature_data()
  form <- y ~ 0 + trait + latent(0 + trait | unit, d = 1)
  not_used <- function(fit) expect_null(fit$opt$gaussian_hessian)
  gappy <- data
  gappy$y[3] <- NA
  not_used(curvature_fit(form, gappy))
  not_used(curvature_fit(form, data[-3, ]))
  not_used(curvature_fit(y ~ 0 + trait + indep(0 + trait | unit), data))
  tiny <- data
  tiny$y <- tiny$y * 1e-4
  not_used(curvature_fit(form, tiny))
  not_used(curvature_fit(form, data, aghq_ridge = 2))
  not_used(curvature_fit(form, data, optimizer = "optim"))
  not_used(curvature_fit(form, data, optArgs = list(lower = -50)))
  data$batch <- factor(rep(1:8, length.out = nrow(data)))
  not_used(curvature_fit(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) + (1 | batch), data))
  counts <- data
  counts$y <- withr::with_seed(1, rpois(nrow(data), 3))
  not_used(suppressMessages(suppressWarnings(gllvmTMB(
    form, data = counts, trait = "trait", unit = "unit", family = poisson(),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  ))))
})

test_that("a gradient that disagrees with TMB refuses the curvature", {
  data <- curvature_data()
  form <- y ~ 0 + trait + latent(0 + trait | unit, d = 1)
  spec <- curvature_spec(form, data, FALSE)
  obj <- spec$fit$tmb_obj
  before <- obj$env$last.par
  expect_true(.gllvmTMB_gaussian_curvature_agrees(obj, spec$spec))
  wrong <- spec$spec
  wrong$sigma2_fixed <- wrong$sigma2_fixed + 0.05
  wrong$rest <- wrong$rest * 1.01
  expect_false(.gllvmTMB_gaussian_curvature_agrees(obj, wrong))
  expect_identical(obj$env$last.par, before)
})

test_that("a failed exact search falls back to the ordinary one", {
  data <- curvature_data()
  form <- y ~ 0 + trait + latent(0 + trait | unit, d = 1)
  old <- curvature_fit(form, data, gaussian_hessian = FALSE)
  real <- .gllvmTMB_gaussian_curvature
  calls <- 0L
  local_mocked_bindings(.gllvmTMB_gaussian_curvature = function(par, spec) {
    calls <<- calls + 1L
    out <- real(par, spec)
    ## The first call is the gradient check made before the search.
    if (calls > 1L) out$hessian[] <- NaN
    out
  })
  new <- curvature_fit(form, data)
  expect_gt(calls, 1L)
  expect_identical(new$opt$gaussian_hessian, "fallback")
  expect_equal(new$opt$objective, old$opt$objective, tolerance = 1e-10)
})

test_that("gaussian_hessian is a validated flag", {
  expect_true(gllvmTMBcontrol()$gaussian_hessian)
  expect_false(gllvmTMBcontrol(gaussian_hessian = FALSE)$gaussian_hessian)
  expect_error(gllvmTMBcontrol(gaussian_hessian = NA), "gaussian_hessian")
})

test_that("a search that ends on the mirror image gives the same loadings and scores", {
  data <- curvature_data()
  form <- y ~ 0 + trait + x + latent(0 + trait | unit, d = 2)
  for (REML in c(FALSE, TRUE)) {
    fit <- curvature_fit(form, data, REML = REML, n_init = 1L)
    ordinary <- .gllvmTMB_run_nlminb
    mirrored <- 0L
    flipped <- NULL
    local({
      ## Reverse the second axis of whatever the exact search returns.
      local_mocked_bindings(.gllvmTMB_run_nlminb = function(args) {
        out <- ordinary(args)
        if (!is.null(args$hessian)) {
          second <- which(names(args$start) == "theta_rr_B")[c(2L, 7:9)]
          out$par[second] <- -out$par[second]
          mirrored <<- mirrored + 1L
        }
        out
      })
      flipped <<- curvature_fit(form, data, REML = REML, n_init = 1L)
    })
    expect_gt(mirrored, 0L)
    expect_identical(flipped$opt$gaussian_hessian, "used")
    expect_equal(flipped$report$Lambda_B, fit$report$Lambda_B, tolerance = 1e-8)
    expect_equal(getLV(flipped), getLV(fit), tolerance = 1e-6)
    expect_equal(flipped$opt$objective, fit$opt$objective,
                 tolerance = 1e-10)
  }
})

test_that("small data sets get ten starts, unless the user chose the number", {
  form <- y ~ 0 + trait + x + latent(0 + trait | unit, d = 1)
  starts <- function(data, formula = form, ...) {
    labels <- curvature_fit(formula, data, ...)$restart_history$start_label
    sum(labels != "svd")
  }
  small <- curvature_data(p = 4L, n = 25L)
  expect_identical(starts(small), 10L)
  expect_identical(starts(small, REML = TRUE), 10L)
  expect_identical(starts(small, n_init = 3L), 3L)
  expect_identical(starts(small, n_init = 1L), 1L)
  expect_identical(starts(small, gaussian_hessian = FALSE), 3L)
  ## The limit is 1000 observations.
  expect_identical(starts(curvature_data(p = 5L, n = 200L)), 10L)
  expect_identical(starts(curvature_data(p = 5L, n = 201L)), 3L)
  ## Penalised fits and fits with starts from the user keep three.
  expect_identical(starts(small, loading_ridge = 2), 3L)
  expect_identical(starts(small, start_from = curvature_fit(form, small)), 3L)
  expect_identical(starts(small, start_method = list(method = "indep")), 3L)
  ## A model the exact search does not cover.
  small$group <- factor(rep(1:5, each = 4L, length.out = nrow(small)))
  expect_identical(
    starts(small, y ~ 0 + trait + (1 | group) + latent(0 + trait | unit, d = 1)),
    3L
  )
})

test_that("ten starts find an optimum that three miss", {
  ## Seed 1236 of dev/aireml-timing/hard_compare.R: 6 traits, 25 units.
  withr::local_seed(1236)
  p <- sample(4:8, 1); n <- sample(c(15, 25, 40, 60), 1)
  K <- sample(1:2, 1); sd_l <- sample(c(0.3, 0.8, 2), 1)
  loadings <- matrix(rnorm(K * p, 0, sd_l), p)
  x <- matrix(rnorm(p * n), p)
  y <- loadings %*% matrix(rnorm(K * n), K) + 0.3 * x +
    runif(p, 0.1, 1.5) * matrix(rnorm(p * n), p)
  data <- data.frame(y = c(y), x = c(x), trait = factor(rep(1:p, n)),
                     unit = factor(rep(1:n, each = p)))
  form <- y ~ 0 + trait + x + latent(0 + trait | unit, d = 1)
  three <- curvature_fit(form, data, REML = TRUE, n_init = 3L)
  ten <- curvature_fit(form, data, REML = TRUE)
  expect_equal(ten$opt$objective, 192.1757, tolerance = 1e-5)
  expect_gt(three$opt$objective - ten$opt$objective, 1)
})

test_that("standard errors from the exact Hessian match finite differences", {
  data <- curvature_data(p = 6L, n = 80L)
  form <- y ~ 0 + trait + x + latent(0 + trait | unit, d = 2)
  for (REML in c(FALSE, TRUE)) {
    fit <- suppressMessages(suppressWarnings(gllvmTMB(
      form, data = data, trait = "trait", unit = "unit", REML = REML
    )))
    expect_identical(fit$opt$gaussian_hessian, "used")
    differenced <- TMB::sdreport(fit$tmb_obj, par.fixed = fit$opt$par)
    expect_true(fit$sd_report$pdHess)
    expect_identical(dimnames(fit$sd_report$cov.fixed),
                     dimnames(differenced$cov.fixed))
    for (part in c("fixed", "random", "report")) {
      expect_equal(summary(fit$sd_report, part), summary(differenced, part),
                   tolerance = 1e-4, label = paste(part, REML))
    }
  }
})

test_that("the exact Hessian reaches the standard errors only when it was used", {
  seen <- list()
  real <- TMB::sdreport
  testthat::local_mocked_bindings(
    sdreport = function(obj, par.fixed = NULL, hessian.fixed = NULL, ...) {
      seen[[length(seen) + 1L]] <<- !is.null(hessian.fixed)
      real(obj, par.fixed = par.fixed, hessian.fixed = hessian.fixed, ...)
    }, .package = "TMB"
  )
  data <- curvature_data(p = 4L, n = 40L)
  form <- y ~ 0 + trait + latent(0 + trait | unit, d = 1)
  fit <- function(...) suppressMessages(suppressWarnings(gllvmTMB(
    form, data = data, trait = "trait", unit = "unit", ...
  )))
  fit()
  fit(control = gllvmTMBcontrol(gaussian_hessian = FALSE))
  expect_identical(unlist(seen), c(TRUE, FALSE))
})

test_that("constrained refits use as many starts as the fit they are compared with", {
  small <- curvature_data(p = 4L, n = 25L)
  form <- y ~ 0 + trait + x + latent(0 + trait | unit, d = 1)
  ten <- curvature_fit(form, small)
  expect_identical(.gllvmTMB_match_starts(gllvmTMBcontrol(), ten)$n_init, 10L)
  expect_identical(.gllvmTMB_match_starts(gllvmTMBcontrol(n_init = 3L), ten)$n_init, 3L)
  expect_identical(.gllvmTMB_more_starts(ten$restart_history), 20L)
  expect_identical(
    .gllvmTMB_more_starts(curvature_fit(form, small, n_init = 3L)$restart_history), 5L
  )

  used <- integer()
  real <- gllvmTMB
  testthat::local_mocked_bindings(gllvmTMB = function(...) {
    fit <- real(...)
    used <<- c(used, .gllvmTMB_starts_used(fit$restart_history))
    fit
  })
  suppressMessages(suppressWarnings(
    suggest_lambda_constraint(ten, convention = "profile_retention")
  ))
  expect_true(length(used) > 0L && all(used == 10L))
  used <- integer()
  with_se <- suppressMessages(suppressWarnings(real(
    form, data = small, trait = "trait", unit = "unit"
  )))
  suppressMessages(suppressWarnings(loading_profile(with_se, n_grid = 3L)))
  expect_true(length(used) > 0L && all(used == 10L))
})

test_that("cell standard errors are worked out on request and match the full report", {
  data <- curvature_data(p = 4L, n = 30L)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
    data = data, trait = "trait", unit = "unit"
  )))
  expect_true(fit$integrated_gaussian_diag_B)
  expect_false("s_B_conditional_mean" %in% names(fit$sd_report$value))

  full_data <- fit$tmb_data
  full_data$report_cell_mean_se <- 1L
  full <- fit
  obj <- TMB::MakeADFun(full_data, fit$tmb_params, map = fit$tmb_map,
                        random = "z_B", DLL = "gllvmTMB", silent = TRUE)
  full$sd_report <- TMB::sdreport(obj, par.fixed = fit$opt$par,
                                  getReportCovariance = FALSE)
  invisible(fit$tmb_obj$fn(fit$opt$par + 0.3)) # away from the optimum
  before <- fit$tmb_obj$env$last.par
  on_request <- getREsd(fit, "diag_unit")
  expect_equal(on_request, getREsd(full, "diag_unit"), tolerance = 1e-5)
  expect_identical(getREsd(fit, "diag_unit"), on_request)
  gone <- fit
  gone$tmb_obj <- NULL
  expect_error(getREsd(gone, "diag_unit"), class = "gllvmTMB_getREsd_cell_failed")
  expect_identical(fit$tmb_obj$env$last.par, before)
  expect_equal(as.numeric(fit$tmb_obj$env$data$report_cell_mean_se), 0)

  flat <- fit
  flat$sd_report$pdHess <- FALSE
  expect_warning(none <- getREsd(flat, "diag_unit"), "not positive-definite")
  expect_true(all(is.na(none)) && identical(dim(none), dim(on_request)))
})

## Data from an independent review: a third of the seeds have a large scale, and
## many have a trait variance that collapses to zero.
collapse_fit <- function(seed, ...) {
  withr::local_seed(seed)
  p <- sample(3:7, 1); n <- sample(c(20, 30, 60), 1); K <- sample(1:2, 1)
  if (p < 4) K <- 1
  scale <- sample(c(1, 1, 100), 1)
  loadings <- matrix(rnorm(K * p, 0, 1), p)
  y <- scale * (loadings %*% matrix(rnorm(K * n), K) +
                  runif(p, 0.02, 1) * matrix(rnorm(p * n), p))
  x <- matrix(rnorm(p * n), p)
  data <- data.frame(y = c(y), x = c(x), trait = factor(rep(1:p, n)),
                     unit = factor(rep(1:n, each = p)))
  form <- stats::as.formula(sprintf(
    "y ~ 0 + trait + x + latent(0 + trait | unit, d = %d)", K
  ))
  suppressMessages(suppressWarnings(gllvmTMB(
    form, data = data, trait = "trait", unit = "unit", ...
  )))
}

test_that("a collapsed or weakly determined variance does not lose the standard errors", {
  for (case in list(c(59, 0), c(72, 1), c(107, 1), c(11, 0), c(35, 0))) {
    fit <- collapse_fit(case[1], REML = case[2] == 1)
    label <- paste("seed", case[1])
    expect_identical(fit$opt$gaussian_hessian, "used", label = label)
    expect_true(fit$sd_report$pdHess, label = label)
    expect_true(all(is.finite(fit$sd_report$cov.fixed)), label = label)
    if (case[2] == 0) {
      expect_true(all(is.finite(getREsd(fit, "diag_unit"))), label = label)
    }
  }
})

test_that("standard_errors() gives exactly the standard errors of the fit", {
  for (REML in c(FALSE, TRUE)) {
    now <- collapse_fit(1, REML = REML)
    later <- standard_errors(collapse_fit(1, REML = REML,
                                          control = gllvmTMBcontrol(se = FALSE)))
    expect_identical(later$sd_report$cov.fixed, now$sd_report$cov.fixed)
    expect_identical(later$sd_report$sd, now$sd_report$sd)
  }
})

test_that("the closed-form objective matches TMB and an unconfirmed search is refused", {
  for (REML in c(FALSE, TRUE)) {
    fit <- collapse_fit(1, REML = REML)
    env <- fit$tmb_obj$env
    spec <- .gllvmTMB_gaussian_curvature_setup(
      fit$tmb_obj, data = fit$tmb_data, map = fit$tmb_map,
      parameters = fit$tmb_params,
      random = unique(names(env$last.par)[env$random]),
      REML = REML, estimator = "ml", control = fit$control
    )
    withr::local_seed(4)
    gap <- replicate(5, {
      par <- fit$opt$par + rnorm(length(fit$opt$par), 0, 0.2)
      as.numeric(fit$tmb_obj$fn(par)) - .gllvmTMB_gaussian_objective(par, spec)
    })
    expect_lt(diff(range(gap)), 1e-6)

    args <- list(start = fit$opt$par + 0.1, objective = fit$tmb_obj$fn,
                 gradient = fit$tmb_obj$gr)
    found <- .gllvmTMB_run_nlminb_closed(args, spec)
    expect_equal(found$objective, fit$opt$objective, tolerance = 1e-8)

    ## A TMB objective or gradient that disagrees at the end sends it back.
    off <- args
    off$objective <- function(par) fit$tmb_obj$fn(par) + 0.01 * sum(par^2)
    expect_null(.gllvmTMB_run_nlminb_closed(off, spec))
    off <- args
    off$gradient <- function(par) fit$tmb_obj$gr(par) + 0.01
    expect_null(.gllvmTMB_run_nlminb_closed(off, spec))

    ## So does a search cut short.
    off <- args
    off$control <- list(iter.max = 1)
    expect_null(.gllvmTMB_run_nlminb_closed(off, spec))

    ## So does a missing TMB value at the start. nlminb() can then stop at once
    ## and report convergence with an infinite objective, which no tolerance
    ## relative to that objective would refuse.
    off <- args
    calls <- 0
    off$objective <- function(par) {
      calls <<- calls + 1
      if (calls == 1) NaN else fit$tmb_obj$fn(par)
    }
    local({
      local_mocked_bindings(.gllvmTMB_run_nlminb = function(args) {
        list(par = args$start, objective = Inf, convergence = 0L)
      })
      expect_null(.gllvmTMB_run_nlminb_closed(off, spec))
    })
  }
})
