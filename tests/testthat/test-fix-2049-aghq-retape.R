# #2049: cap-1 recovery differentiated the honest AGHQ objective by central
# differences, and every probe rebuilt the tape. One gradient was about
# 2 * length(par) retapes. The live tape is built once and re-reads the
# adaptation arrays. This file checks that those values match the retaped
# objective and that a gradient does not rebuild the tape per coordinate.

.fix2049_cell <- function(seed = 2049L, n = 30L, p = 5L, q = 2L) {
  set.seed(seed)
  L <- matrix(stats::rnorm(p * q, 0, 0.5), p, q)
  L[upper.tri(L)] <- 0
  diag(L) <- abs(diag(L)) + 0.4
  U <- matrix(stats::rnorm(n * q), n, q)
  b0 <- stats::rnorm(p, 0, 0.3)
  eta <- sweep(U %*% t(L), 2, b0, "+")
  Y <- matrix(stats::rbinom(n * p, 1, stats::plogis(eta)), n, p)
  colnames(Y) <- sprintf("sp%02d", seq_len(p))
  df <- as.data.frame(Y)
  df$site <- factor(seq_len(n))
  list(
    df = df,
    fml = stats::as.formula(sprintf(
      "traits(%s) ~ 1 + latent(1 | site, d = %d, unique = FALSE)",
      paste(colnames(Y), collapse = ", "), q
    ))
  )
}

.fix2049_reset_trace <- function() {
  tr <- gllvmTMB:::.gllvmTMB_aghq_tape_trace
  tr$live_builds <- 0L
  tr$live_evals <- 0L
  tr$surrogate_retapes <- 0L
  tr$live_error <- NULL
  tr
}

.fix2049_objects <- function() {
  cell <- .fix2049_cell()
  lap <- suppressWarnings(gllvmTMB::gllvmTMB(
    cell$fml, data = cell$df, family = stats::binomial(),
    control = gllvmTMB::gllvmTMBcontrol(
      se = FALSE, n_init = 1L, init_jitter = 0,
      laplace_auto_refit = FALSE
    )
  ))
  d_B <- nrow(lap$tmb_params$z_B)
  n_sites <- ncol(lap$tmb_params$z_B)
  par <- lap$opt$par
  ad <- gllvmTMB:::.gllvmTMB_aghq_adapt(lap$tmb_obj, par, d_B, n_sites)
  grid <- gllvmTMB:::.gllvmTMB_aghq_grid(d_B, 9L)
  data_aghq <- lapply(lap$tmb_data, identity)
  data_aghq$use_aghq <- 1L
  data_aghq$aghq_d <- as.integer(d_B)
  data_aghq$aghq_nodes <- grid$nodes
  data_aghq$aghq_logw <- as.numeric(grid$logw)
  data_aghq$aghq_mode <- ad$mode
  data_aghq$aghq_Lt <- ad$Lt
  data_aghq$aghq_logdet <- as.numeric(ad$logdet)
  map_aghq <- lap$tmb_map
  map_aghq$z_B <- factor(rep(NA_integer_, length(lap$tmb_params$z_B)))
  obj_try <- TMB::MakeADFun(
    data = data_aghq, parameters = lap$tmb_params, map = map_aghq,
    random = NULL, DLL = lap$tmb_obj$env$DLL, silent = TRUE
  )
  obj_try <- gllvmTMB:::.gllvmTMB_attach_fixed_priors(obj_try, NULL)
  obj_try <- gllvmTMB:::.gllvmTMB_attach_kernel_psi_sd_prior(obj_try, NULL)
  obj_try <- gllvmTMB:::.gllvmTMB_attach_residual_sd_prior(obj_try, NULL)
  list(
    lap = lap, obj_try = obj_try, d_B = d_B, n_sites = n_sites,
    par = par, map_aghq = map_aghq, ad = ad
  )
}

test_that("live AGHQ tape matches retaped honest values and bounds tape builds (#2049)", {
  skip_on_cran()
  built <- .fix2049_objects()
  tr <- .fix2049_reset_trace()
  ridge <- 2
  live <- gllvmTMB:::.gllvmTMB_aghq_live_value(
    obj_try = built$obj_try, obj_lap = built$lap$tmb_obj,
    tmb_params = built$lap$tmb_params, map_aghq = built$map_aghq,
    fixed_prior_spec = NULL, kernel_psi_sd_prior_spec = NULL,
    residual_sd_prior = NULL, d_B = built$d_B, n_sites = built$n_sites,
    ridge_tau = ridge
  )
  expect_null(tr$live_error)
  expect_identical(tr$live_builds, 1L)
  expect_null(built$obj_try$env$data$aghq_live_adapt)
  expect_identical(names(live$obj$par), names(built$obj_try$par))

  retaped <- function(p) {
    gllvmTMB:::.gllvmTMB_aghq_sync_surrogate(
      built$obj_try, built$lap$tmb_obj, p, built$d_B, built$n_sites
    )
    gllvmTMB:::.gllvmTMB_aghq_honest_value(built$obj_try, p, ridge)
  }
  # The sync counter includes this reference. Record it, then compare values.
  probes <- list(built$par)
  h <- 1e-5 * pmax(1, abs(built$par))
  for (i in c(1L, length(built$par))) {
    e <- numeric(length(built$par))
    e[i] <- h[i]
    probes[[length(probes) + 1L]] <- built$par + e
    probes[[length(probes) + 1L]] <- built$par - e
  }
  live_vals <- vapply(probes, live$value, numeric(1))
  ref_before <- tr$surrogate_retapes
  ref_vals <- vapply(probes, retaped, numeric(1))
  expect_equal(live_vals, ref_vals, tolerance = 1e-8)
  expect_identical(tr$surrogate_retapes - ref_before, length(probes))

  # A full central-difference gradient must not retape once per coordinate.
  fd <- function(f, p) {
    hh <- 1e-5 * pmax(1, abs(p))
    vapply(seq_along(p), function(i) {
      e <- numeric(length(p))
      e[i] <- hh[i]
      (f(p + e) - f(p - e)) / (2 * hh[i])
    }, numeric(1))
  }
  evals_before <- tr$live_evals
  retapes_before <- tr$surrogate_retapes
  t_live <- system.time(g_live <- fd(live$value, built$par))
  expect_identical(tr$surrogate_retapes, retapes_before)
  expect_identical(tr$live_evals - evals_before, 2L * length(built$par))
  expect_identical(tr$live_builds, 1L)
  retapes_at_ref <- tr$surrogate_retapes
  t_ref <- system.time(g_ref <- fd(retaped, built$par))
  expect_identical(tr$surrogate_retapes - retapes_at_ref, 2L * length(built$par))
  expect_equal(g_live, g_ref, tolerance = 1e-5)
  expect_lt(t_live[["elapsed"]], t_ref[["elapsed"]])
  expect_true(all(is.finite(g_live)))
})

test_that("recovery descent syncs the surrogate tape at most once per iteration (#2049)", {
  skip_on_cran()
  built <- .fix2049_objects()
  tr <- .fix2049_reset_trace()
  ridge <- 2
  live <- gllvmTMB:::.gllvmTMB_aghq_live_value(
    obj_try = built$obj_try, obj_lap = built$lap$tmb_obj,
    tmb_params = built$lap$tmb_params, map_aghq = built$map_aghq,
    fixed_prior_spec = NULL, kernel_psi_sd_prior_spec = NULL,
    residual_sd_prior = NULL, d_B = built$d_B, n_sites = built$n_sites,
    ridge_tau = ridge
  )
  F0 <- live$value(built$par)
  run_one <- function(par, .obj, .iter_cap = 25L, .ridge_tau = NULL) {
    raw <- stats::nlminb(
      par, .obj$fn, .obj$gr,
      control = list(iter.max = .iter_cap, eval.max = max(2L * .iter_cap, 1L))
    )
    if (is.null(raw$message)) raw$message <- ""
    raw
  }
  tr$surrogate_retapes <- 0L
  rec <- gllvmTMB:::.gllvmTMB_aghq_recover_descent(
    live$value, built$obj_try, built$par, F0, ridge, run_one,
    max_iter = 1L, sync = live$sync
  )
  expect_false(is.null(rec))
  expect_identical(tr$live_builds, 1L)
  expect_lte(tr$surrogate_retapes, 1L)
  expect_gte(tr$live_evals, 2L * length(built$par))
  expect_lte(rec$F, F0 + 1e-8)
  expect_true(all(is.finite(rec$grad)))
})
