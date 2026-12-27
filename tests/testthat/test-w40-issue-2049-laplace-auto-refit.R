## The generator from #2049 with a smaller panel. Seed 102 also stalls
## on the default 9^3 grid and exercises first-order recovery.
.w40_2049_panel <- function(seed = 1164002L) {
  withr::local_seed(seed)
  n <- 12L
  s <- 6L
  d <- 3L
  L <- matrix(rnorm(s * d, sd = 0.6), s, d)
  L[upper.tri(L)] <- 0
  diag(L) <- abs(diag(L)) + 0.5
  U <- matrix(rnorm(n * d), n, d)
  eta <- sweep(U %*% t(L), 2, rnorm(s, sd = 0.5), "+")
  data.frame(
    site = factor(rep(seq_len(n), s)),
    trait = factor(rep(sprintf("sp%02d", seq_len(s)), each = n)),
    value = rbinom(n * s, 1, plogis(eta))
  )
}

## Count actual AD recordings, including obj$retape() inside MakeADFun.
## A failed live recording exercises the double-only fallback.
.w40_2049_count <- function(expr, allow_live = TRUE) {
  make <- get("MakeADFunObject", asNamespace("TMB"))
  builds <- live <- laplace_runs <- 0L
  optimise <- gllvmTMB:::.gllvmTMB_run_nlminb
  testthat::local_mocked_bindings(
    .gllvmTMB_run_nlminb = function(args) {
      if (builds == 0L) laplace_runs <<- laplace_runs + 1L
      optimise(args)
    },
    .package = "gllvmTMB"
  )
  testthat::local_mocked_bindings(
    MakeADFunObject = function(data, ...) {
      if (isTRUE(data$use_aghq == 1L)) {
        if (isTRUE(data$aghq_live_adapt == 1L)) {
          if (!allow_live) stop("Live AGHQ tape unavailable")
          live <<- live + 1L
        }
        builds <<- builds + 1L
      }
      make(data, ...)
    },
    .package = "TMB"
  )
  trace <- gllvmTMB:::.gllvmTMB_aghq_tape_trace
  saved <- as.list(trace)
  on.exit(list2env(saved, envir = trace), add = TRUE)
  result <- force(expr)
  list(result = result, builds = builds, live = live, laplace_runs = laplace_runs,
       probes = trace$live_evals - saved$live_evals,
       syncs = trace$surrogate_retapes - saved$surrogate_retapes)
}

test_that("three-factor auto-refit reuses its tape and matches retaping (#2049)", {
  skip_on_cran()
  dat <- .w40_2049_panel(102L)
  fit <- function() {
    suppressMessages(gllvmTMB::gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 3L, unique = FALSE),
      data = dat, trait = "trait", unit = "site", family = binomial(),
      control = gllvmTMB::gllvmTMBcontrol(
        se = FALSE, n_init = 1L, init_jitter = 0,
        optArgs = list(control = list(iter.max = 80L, eval.max = 180L))
      )
    ))
  }
  fast <- .w40_2049_count(fit())
  fallback <- .w40_2049_count(fit(), allow_live = FALSE)
  ## Reproduce the branch baseline. Record a constant-data tape at every
  ## outer pass and use a separate live evaluator only during recovery.
  original <- gllvmTMB:::.gllvmTMB_aghq_probes
  testthat::local_mocked_bindings(
    .gllvmTMB_aghq_restart_runner = function(run, ...) run,
    .gllvmTMB_aghq_probes = function(...) {
      probes <- original(...)
      probes$rejected <- function(...) NULL
      probes
    },
    .package = "gllvmTMB"
  )
  ref <- .w40_2049_count(fit())
  x <- fast$result
  y <- ref$result
  expect_true(isTRUE(x$laplace_auto_refit$triggered))
  expect_true(isTRUE(y$laplace_auto_refit$triggered))
  expect_identical(x$aghq$k, 9L)
  expect_true(x$aghq$converged)
  expect_true(y$aghq$converged)
  expect_gt(x$aghq$passes, 2L)
  expect_gt(fast$laplace_runs, 0L)
  expect_identical(2L * fast$laplace_runs, ref$laplace_runs)
  expect_gte(fast$probes, 2L * length(x$opt$par))
  expect_identical(fast$probes, ref$probes)
  expect_gt(fast$live, 0L)
  expect_lte(fast$live, x$aghq$n_starts)
  expect_lte(fast$syncs, 3L * x$aghq$n_starts)
  expect_lt(fast$builds, fast$probes)
  expect_gt(ref$builds, fast$builds)
  expect_null(x$tmb_obj$env$data$aghq_live_adapt)
  expect_warning(ll_x <- logLik(x), "unpenalised likelihood")
  expect_warning(ll_y <- logLik(y), "unpenalised likelihood")
  expect_identical(as.numeric(ll_x), as.numeric(ll_y))
  expect_identical(suppressMessages(getLoadings(x)), suppressMessages(getLoadings(y)))
  expect_identical(x$opt$par, y$opt$par)
  expect_identical(x$aghq$z_B_mode, y$aghq$z_B_mode)
  expect_identical(x$aghq$start_used, y$aghq$start_used)
  expect_identical(x$aghq$stop_reason, y$aghq$stop_reason)
  ## Releasing the temporary tape must leave the returned object usable.
  expect_identical(x$tmb_obj$env$data$aghq_mode, t(x$aghq$z_B_mode))
  expect_identical(x$tmb_obj$fn(x$opt$par), y$tmb_obj$fn(y$opt$par))
  expect_identical(x$tmb_obj$gr(x$opt$par), y$tmb_obj$gr(y$opt$par))
  expect_identical(x$tmb_obj$report(x$opt$par), y$tmb_obj$report(y$opt$par))
  expect_identical(x$convergence_status, "converged")
  expect_identical(x$convergence_status, y$convergence_status)
  expect_identical(x$fit_health$convergence_status, y$fit_health$convergence_status)

  ## The double evaluator need not round the last bit like an AD tape.
  z <- fallback$result
  expect_identical(fallback$live, 0L)
  expect_lt(fallback$builds, fallback$probes)
  expect_identical(z$convergence_status, y$convergence_status)
  expect_identical(z$aghq$start_used, y$aghq$start_used)
  expect_warning(ll_z <- logLik(z), "unpenalised likelihood")
  expect_lt(abs(as.numeric(ll_z) - as.numeric(ll_y)), 1e-8)
  expect_lt(max(abs(suppressMessages(getLoadings(z) - getLoadings(y)))), 1e-8)
})

test_that("rank-three recovery avoids per-probe tapes even without DATA_UPDATE (#2049)", {
  skip_on_cran()
  ## One independent, reproducible recovery step on a smaller grid.
  ## Test both a fixed-effect prior and the loading ridge in the score.
  lap <- suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 3L, unique = FALSE),
    data = .w40_2049_panel(), trait = "trait", unit = "site", family = binomial(),
    control = gllvmTMB::gllvmTMBcontrol(
      se = FALSE, n_init = 1L, laplace_warn_thresh = FALSE,
      optArgs = list(control = list(iter.max = 2L, eval.max = 6L))
    )
  ))
  p <- lap$opt$par
  d <- nrow(lap$tmb_params$z_B)
  n <- ncol(lap$tmb_params$z_B)
  grid <- gllvmTMB:::.gllvmTMB_aghq_grid(d, 3L)
  map <- lap$tmb_map
  map$z_B <- factor(rep(NA_integer_, n * d))
  tau <- 2
  prior <- data.frame(index = 1L, mean = 0.2, sd = 1.5)
  attr(prior, "n_coefficients") <- sum(names(p) == "b_fix")
  recover <- function(live) {
    ## Identical, independent inner-Newton starting states.
    inner <- TMB::MakeADFun(lap$tmb_data, lap$tmb_params, map = lap$tmb_map,
                            random = "z_B", DLL = "gllvmTMB", silent = TRUE)
    a <- gllvmTMB:::.gllvmTMB_aghq_adapt(inner, p, d, n)
    data <- lap$tmb_data
    data$use_aghq <- 1L
    data$aghq_d <- d
    data$aghq_nodes <- grid$nodes
    data$aghq_logw <- as.numeric(grid$logw)
    data$aghq_mode <- a$mode
    data$aghq_Lt <- a$Lt
    data$aghq_logdet <- a$logdet
    obj <- TMB::MakeADFun(data, lap$tmb_params, map = map,
                          DLL = "gllvmTMB", silent = TRUE)
    obj <- gllvmTMB:::.gllvmTMB_attach_fixed_priors(obj, prior)
    F0 <- gllvmTMB:::.gllvmTMB_aghq_honest_value(obj, p, tau)
    if (live) {
      f <- gllvmTMB:::.gllvmTMB_aghq_live_value(
        obj, inner, lap$tmb_params, map, prior, NULL, NULL, d, n, tau
      )
    } else {
      f <- list(value = function(q) {
        gllvmTMB:::.gllvmTMB_aghq_sync_surrogate(obj, inner, q, d, n)
        gllvmTMB:::.gllvmTMB_aghq_honest_value(obj, q, tau)
      })
    }
    one_step <- function(par, .obj, .iter_cap, .ridge_tau) {
      nlminb(
        par, function(q) gllvmTMB:::.gllvmTMB_aghq_honest_value(.obj, q, .ridge_tau),
        function(q) gllvmTMB:::.gllvmTMB_penalised_gradient(.obj, q, .ridge_tau),
        control = list(iter.max = .iter_cap, eval.max = 4L * .iter_cap)
      )
    }
    gllvmTMB:::.gllvmTMB_aghq_recover_descent(
      f$value, obj, p, F0, tau, one_step, max_iter = 1L, iter_cap = 1L, sync = f$sync
    )
  }
  fast <- .w40_2049_count(recover(TRUE))
  fallback <- .w40_2049_count(recover(TRUE), allow_live = FALSE)
  ref <- .w40_2049_count(recover(FALSE))
  expect_identical(fast$live, 1L)
  expect_identical(fallback$live, 0L)
  expect_identical(ref$result$iterations, 1L)
  expect_gte(ref$builds, 2L * length(p) + 1L)
  for (case in list(fast, fallback)) {
    expect_identical(case$result$iterations, 1L)
    expect_gte(case$probes, 2L * length(p))
    expect_lte(case$syncs, 1L)
    ## The initial frozen tape, a possible live tape, and one centre.
    expect_lte(case$builds, 2L + case$live)
    expect_equal(case$result$F, ref$result$F, tolerance = 1e-10)
    expect_equal(case$result$par, ref$result$par, tolerance = 1e-9)
    expect_equal(case$result$grad, ref$result$grad, tolerance = 1e-7)
  }
})

test_that("batched AGHQ Hessian lookup preserves site blocks and order (#2049)", {
  for (d in 1:3) {
    for (n in c(1L, 4L)) {
      size <- d * n
      H <- matrix(as.double(seq_len(size^2)), size)
      H <- H + t(H) / 2
      for (side in c("U", "L")) {
        sparse <- Matrix::forceSymmetric(Matrix::Matrix(H, sparse = TRUE), uplo = side)
        blocks <- gllvmTMB:::.gllvmTMB_aghq_hessian_blocks(sparse, d, n)
        expect_identical(dim(blocks), c(d * d, n))
        for (s in seq_len(n)) {
          ii <- (s - 1L) * d + seq_len(d)
          expect_identical(matrix(blocks[, s], d), as.matrix(sparse[ii, ii, drop = FALSE]))
        }
      }
    }
  }
})


test_that("automatic Laplace restart reuse requires the same objective and state (#2049)", {
  cache <- new.env(parent = emptyenv())
  obj <- list(env = new.env(parent = emptyenv()))
  e <- obj$env
  e$data <- list(family_id_vec = 1, link_id_vec = 0, y = 1)
  e$par <- c(b_fix = 0, z_B = 0)
  e$random <- 2L
  reset <- function() {
    e$last.par <- e$last.par.best <- e$last.par1 <- e$last.par2 <- e$par
    e$last.par.ok <- NULL
    e$value.best <- Inf
  }
  n <- 0L
  run <- function(p, .ridge_tau = NULL) {
    n <<- n + 1L
    e$last.par.best <- c(b_fix = p, z_B = n)
    e$value.best <- n
    list(par = p, objective = n)
  }
  create <- function(k, d = 3L) {
    ctl <- gllvmTMB::gllvmTMBcontrol()
    ctl$aghq <- k
    gllvmTMB:::.gllvmTMB_aghq_restart_runner(run, cache, obj, ctl, d, "ml", "tmb")
  }
  reset()
  first <- create(FALSE)(0)
  reset()
  expect_identical(create(9L)(0), first)
  expect_identical(n, 1L)
  expect_identical(e$last.par.best, c(b_fix = 0, z_B = 1))
  expect_identical(e$value.best, 1L)
  ## Changed mode, fixed start, penalty, data or rank must each miss.
  expect_identical(create(9L)(0)$objective, 2L)
  reset()
  expect_identical(create(9L)(1)$objective, 3L)
  reset()
  expect_identical(create(9L)(0, 2)$objective, 4L)
  reset()
  e$data$y <- 0
  expect_identical(create(9L)(0)$objective, 5L)
  reset()
  e$data$y <- 1
  expect_identical(create(9L, 2L)(0)$objective, 6L)
})
