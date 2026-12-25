## #1776: AGHQ convergence must be certified on the true (re-adapted)
## AGHQ gradient, not on the inner frozen-adaptation gradient.
##
## The inner optimiser holds the Laplace mode and Cholesky factor fixed.
## At finite node counts the true objective also depends on how that
## adaptation point moves with the parameters, so the inner gradient can
## meet `aghq_grad_tol` / `aghq_grad_tol_rel` while the true gradient does
## not. On current main this q = 1 cell is one such fit:
##   inner max |grad| ~ 1.12e-4 (relative 5.35e-7, below 1e-6)
##   true  max |grad| ~ 2.60e-4 (relative 1.24e-6, above both tolerances)
## and the ordinary adaptation-loop exit still reported `converged = TRUE`.

.tg1776_cell <- function(seed = 11L, lam = 0.5, n = 80L, p = 4L, q = 1L) {
  set.seed(seed)
  Lt <- matrix(stats::rnorm(p * q, 0, lam), p, q)
  u  <- matrix(stats::rnorm(n * q), n, q)
  b  <- stats::rnorm(p, 0.3, 0.4)
  eta <- sweep(u %*% t(Lt), 2, b, "+")
  Y <- matrix(stats::rbinom(n * p, 1, stats::plogis(eta)), n, p)
  colnames(Y) <- paste0("sp", seq_len(p))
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

.tg1776_true_grad <- function(lap, fit) {
  d_B <- nrow(lap$tmb_params$z_B)
  n_sites <- ncol(lap$tmb_params$z_B)
  par <- fit$opt$par
  ridge <- fit$aghq$ridge_tau
  obj_try <- fit$tmb_obj
  F_eval <- function(p) {
    gllvmTMB:::.gllvmTMB_aghq_sync_surrogate(
      obj_try, lap$tmb_obj, p, d_B, n_sites
    )
    gllvmTMB:::.gllvmTMB_aghq_honest_value(obj_try, p, ridge)
  }
  h <- 1e-5 * pmax(1, abs(par))
  g <- vapply(seq_along(par), function(i) {
    e <- numeric(length(par))
    e[i] <- h[i]
    (F_eval(par + e) - F_eval(par - e)) / (2 * h[i])
  }, numeric(1))
  F_eval(par)
  inner <- max(abs(gllvmTMB:::.gllvmTMB_penalised_gradient(obj_try, par, ridge)))
  F <- F_eval(par)
  list(
    inner = inner,
    true = max(abs(g)),
    rel_true = max(abs(g)) / max(1, abs(F)),
    F = F
  )
}

.tg1776_meets_tol <- function(g, fit) {
  is.finite(g$true) && (
    g$true < fit$aghq$grad_tol ||
      (fit$aghq$grad_tol_rel > 0 && g$rel_true < fit$aghq$grad_tol_rel)
  )
}

test_that("#1776: public AGHQ gradient tolerances stay at the documented defaults", {
  ctl <- gllvmTMB::gllvmTMBcontrol()
  expect_identical(ctl$aghq_grad_tol, 1e-4)
  expect_identical(ctl$aghq_grad_tol_rel, 1e-6)
})

test_that("#1776: a converged AGHQ fit has a true gradient inside the stated tolerances", {
  skip_on_cran()
  TMB::openmp(1)
  d <- .tg1776_cell()
  lap <- suppressWarnings(gllvmTMB::gllvmTMB(
    d$fml, data = d$df, family = stats::binomial(),
    control = gllvmTMB::gllvmTMBcontrol(
      se = FALSE, n_init = 1L, init_jitter = 0, laplace_auto_refit = FALSE
    )
  ))
  fit <- suppressWarnings(gllvmTMB::gllvmTMB(
    d$fml, data = d$df, family = stats::binomial(),
    control = gllvmTMB::gllvmTMBcontrol(
      aghq = 9, aghq_ridge = Inf, aghq_multistart = FALSE,
      se = FALSE, n_init = 1L, init_jitter = 0
    )
  ))
  expect_true(isTRUE(fit$aghq$used))
  g <- .tg1776_true_grad(lap, fit)

  ## The inner frozen-node gradient is allowed to be smaller than the true
  ## gradient; that gap is the defect. The certification rule is not.
  expect_true(is.finite(g$inner))
  expect_true(is.finite(g$true))

  if (isTRUE(fit$aghq$converged)) {
    expect_true(
      .tg1776_meets_tol(g, fit),
      info = sprintf(
        "converged=TRUE but true max |grad| = %.6g (rel %.6g); inner = %.6g",
        g$true, g$rel_true, g$inner
      )
    )
    ## Reported grad_max is the true AGHQ gradient, not the frozen-node one.
    expect_equal(fit$aghq$grad_max, g$true, tolerance = 5e-4)
  } else {
    ## If recovery cannot reach a true stationary point, the fit must not
    ## claim convergence, and the reported gradient must be the true one.
    expect_false(grepl("^converged", fit$aghq$stop_reason))
    expect_equal(fit$aghq$grad_max, g$true, tolerance = 5e-4)
    expect_false(.tg1776_meets_tol(g, fit))
  }
})

test_that("#1776: default tolerances are not loosened to hide a true-gradient miss", {
  skip_on_cran()
  d <- .tg1776_cell()
  fit <- suppressWarnings(gllvmTMB::gllvmTMB(
    d$fml, data = d$df, family = stats::binomial(),
    control = gllvmTMB::gllvmTMBcontrol(
      aghq = 9, aghq_ridge = Inf, aghq_multistart = FALSE,
      se = FALSE, n_init = 1L, init_jitter = 0
    )
  ))
  expect_identical(fit$aghq$grad_tol, 1e-4)
  expect_identical(fit$aghq$grad_tol_rel, 1e-6)
  expect_identical(fit$aghq$converged, grepl("^converged", fit$aghq$stop_reason))
})
