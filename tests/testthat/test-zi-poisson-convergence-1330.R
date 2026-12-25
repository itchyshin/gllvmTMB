## Issue #1330: zi_poisson() latent fits failed to converge on 18-38% of
## simulated datasets (optimiser code 1, NA/NaN function evaluation,
## max|grad| 1e5-1e11). The remaining cause after the start-value fix is a
## Laplace curvature spike: zero inflation is not log-concave in eta, so
## one unit's conditional Hessian can cancel. These tests pin:
##   * the ZIP kernel stays finite when exp(eta) would overflow;
##   * AGHQ now runs for zi_poisson();
##   * the campaign fixture cell 10, rep 2 is rescued on the default path;
##   * turning the rescue off still returns the failed Laplace fit, so the
##     convergence checks themselves are unchanged.

.issue_1330_long <- function(path) {
  Yw <- utils::read.csv(path, stringsAsFactors = FALSE)
  spp <- setdiff(names(Yw), "site")
  dat <- do.call(rbind, lapply(spp, function(sp) {
    data.frame(
      site = factor(Yw$site, levels = Yw$site),
      trait = factor(sp, levels = spp),
      value = Yw[[sp]]
    )
  }))
  rownames(dat) <- NULL
  dat
}

.issue_1330_small <- function(n_site = 24L, n_trait = 3L, seed = 1330L) {
  set.seed(seed)
  lam <- c(0.55, -0.35, 0.4)[seq_len(n_trait)]
  b0 <- c(1.1, 0.7, 1.3)[seq_len(n_trait)]
  u <- stats::rnorm(n_site)
  eta <- matrix(b0, n_site, n_trait, byrow = TRUE) + outer(u, lam)
  y <- matrix(stats::rpois(n_site * n_trait, exp(eta)), n_site, n_trait) *
    matrix(stats::rbinom(n_site * n_trait, 1, 0.8), n_site, n_trait)
  data.frame(
    site = factor(rep(seq_len(n_site), times = n_trait)),
    trait = factor(rep(paste0("t", seq_len(n_trait)), each = n_site)),
    value = as.vector(y)
  )
}

test_that("#1330 zi_poisson stays finite when exp(eta) would overflow", {
  skip_on_cran()
  dat <- .issue_1330_small()
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, family = zi_poisson(), unit = "site",
    control = gllvmTMBcontrol(se = FALSE, laplace_auto_refit = FALSE)
  )))
  obj <- fit$tmb_obj
  p <- fit$opt$par
  p[names(p) == "theta_rr_B"] <- 1e-12
  ## eta = 700 still forms mu = exp(700) and can NaN in the inner solve;
  ## above 700 the cap keeps mu and its derivatives finite.
  for (eta in c(30, 80, 140, 800, 1000)) {
    p1 <- p
    p1[names(p1) == "b_fix"] <- eta
    fn <- as.numeric(obj$fn(p1))
    gr <- as.numeric(obj$gr(p1))
    expect_true(is.finite(fn), info = paste("fn eta", eta))
    expect_true(all(is.finite(gr)), info = paste("gr eta", eta))
  }
})

test_that("#1330 AGHQ runs for zi_poisson latent fits", {
  skip_on_cran()
  dat <- .issue_1330_small()
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, family = zi_poisson(), unit = "site",
    control = gllvmTMBcontrol(aghq = 5L, se = FALSE, aghq_ridge = Inf)
  )))
  expect_true(isTRUE(fit$aghq$used))
  expect_false(grepl("zero-inflated", paste(fit$aghq$reason, collapse = " ")))
  expect_true(isTRUE(fit$aghq$converged))
  expect_true(is.finite(as.numeric(fit$opt$objective)))
})

test_that("#1330 a healthy default zi_poisson fit stays on Laplace", {
  skip_on_cran()
  dat <- .issue_1330_small()
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, family = zi_poisson(), unit = "site",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  expect_false(isTRUE(fit$aghq$used))
  expect_null(fit$zi_poisson_aghq_rescue)
  expect_identical(fit$opt$convergence, 0L)
  expect_true(is.finite(as.numeric(fit$fit_health$max_gradient)))
  expect_lt(fit$fit_health$max_gradient, 1)
})

test_that("#1330 cell 10 rep 2 default fit is rescued from the Laplace spike", {
  skip_on_cran()
  path <- testthat::test_path("fixtures", "issue-1330-cell10-rep02.csv")
  dat <- .issue_1330_long(path)
  warns <- character()
  fit <- withCallingHandlers(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
      data = dat, family = zi_poisson(), unit = "site"
    ),
    warning = function(w) {
      warns <<- c(warns, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_true(isTRUE(fit$aghq$used))
  expect_true(isTRUE(fit$aghq$converged))
  expect_true(isTRUE(fit$zi_poisson_aghq_rescue$triggered) ||
                isTRUE(fit$laplace_auto_refit$triggered))
  expect_true(is.finite(as.numeric(fit$opt$objective)))
  expect_true(isTRUE(fit$sd_report$pdHess))
  expect_true(is.finite(fit$aghq$grad_max))
  expect_lt(fit$aghq$grad_max, 1)
  ll <- as.numeric(suppressWarnings(stats::logLik(fit)))
  expect_true(is.finite(ll))
  ## The unrescued Laplace spike on this fixture sits near -3034 with
  ## max|grad| ~ 1e6. The quadrature optimum is several nats lower.
  expect_lt(ll, -3036)
  expect_true(all(is.finite(fit$opt$par)))
  expect_false(any(grepl("NA/NaN function evaluation|NaNs produced", warns)))
})

test_that("#1330 turning the rescue off still returns the failed Laplace fit", {
  skip_on_cran()
  path <- testthat::test_path("fixtures", "issue-1330-cell10-rep02.csv")
  dat <- .issue_1330_long(path)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
    data = dat, family = zi_poisson(), unit = "site",
    control = gllvmTMBcontrol(laplace_auto_refit = FALSE)
  )))
  expect_false(isTRUE(fit$aghq$used))
  expect_identical(fit$opt$convergence, 1L)
  expect_false(isTRUE(fit$sd_report$pdHess))
  expect_gt(fit$fit_health$max_gradient, 1e3)
  expect_lt(fit$fit_health$min_random_curvature,
            gllvmTMB:::.gllvmTMB_zi_degenerate_curvature_tol)
})
