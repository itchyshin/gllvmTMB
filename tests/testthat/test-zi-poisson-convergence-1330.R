## Issue #1330: zi_poisson() latent fits failed to converge on 18-38% of
## simulated datasets (optimiser code 1, NA/NaN function evaluation,
## max|grad| 1e5-1e11). The remaining cause after the start-value fix is a
## Laplace curvature spike: zero inflation is not log-concave in eta, so
## one unit's conditional Hessian can cancel. These tests pin:
##   * AGHQ now runs for zi_poisson();
##   * the campaign fixture cell 10, rep 2 is rescued on the default path;
##   * models the rescue does not cover, and rank selection, are unchanged;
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
  ## "NaNs produced" can remain: it comes from the standard errors of the
  ## Laplace fit that is replaced.
  expect_false(any(grepl("NA/NaN function evaluation", warns)))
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

## An iteration cap makes the Laplace optimiser fail (code 1), which is what
## triggers the rescue; only the eligibility of the model differs below.
.issue_1330_capped <- function(formula, dat, ...) {
  gllvmTMB(
    formula, data = dat, family = zi_poisson(), unit = "site",
    control = gllvmTMBcontrol(
      se = FALSE, n_init = 1L,
      optArgs = list(control = list(iter.max = 2L)), ...
    )
  )
}

.issue_1330_run <- function(expr) {
  warns <- list()
  msgs <- list()
  fit <- withCallingHandlers(
    expr,
    warning = function(w) {
      warns[[length(warns) + 1L]] <<- w
      invokeRestart("muffleWarning")
    },
    message = function(m) {
      msgs[[length(msgs) + 1L]] <<- m
      invokeRestart("muffleMessage")
    }
  )
  list(fit = fit, warns = warns, msgs = msgs)
}

.issue_1330_count <- function(conds, class) {
  sum(vapply(conds, inherits, logical(1), what = class))
}

.issue_1330_rescues <- function(msgs) {
  .issue_1330_count(msgs, "gllvmTMB_zi_poisson_aghq_rescue") +
    .issue_1330_count(msgs, "gllvmTMB_zi_poisson_aghq_rescue_failed")
}

test_that("#1330 the rescue runs for an eligible model with 2 latent factors", {
  skip_on_cran()
  dat <- .issue_1330_small(n_trait = 3L)
  res <- .issue_1330_run(.issue_1330_capped(
    value ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE), dat
  ))
  ## Attempted: the success or the failure message, depending on the refit.
  expect_identical(.issue_1330_rescues(res$msgs), 1L)
})

test_that("#1330 a model the rescue does not cover is fitted and warned as before", {
  skip_on_cran()
  dat <- .issue_1330_small()
  dat$g <- factor(as.integer(dat$site) %% 6L)
  formulas <- list(
    "3 factors" = value ~ 0 + trait + latent(0 + trait | site, d = 3, unique = FALSE),
    "ordinary latent()" = value ~ 0 + trait + latent(0 + trait | site, d = 1),
    "no latent()" = value ~ 0 + trait,
    "indep()" = value ~ 0 + trait + indep(0 + trait | site),
    "other random effect" = value ~ 0 + trait + (1 | g) +
      latent(0 + trait | site, d = 2, unique = FALSE)
  )
  for (nm in names(formulas)) {
    res <- .issue_1330_run(.issue_1330_capped(formulas[[nm]], dat))
    off <- .issue_1330_run(.issue_1330_capped(
      formulas[[nm]], dat, laplace_auto_refit = FALSE
    ))
    expect_identical(res$fit$opt$convergence, 1L, info = nm)
    expect_false(isTRUE(res$fit$aghq$used), info = nm)
    expect_identical(.issue_1330_rescues(res$msgs), 0L, info = nm)
    ## A capped search is neither degenerate nor absurd, so it is silent.
    expect_identical(
      .issue_1330_count(res$warns, "gllvmTMB_zi_nonconvergence"), 0L, info = nm
    )
    ## The user never asked for AGHQ, so nothing may say that they did.
    expect_identical(
      .issue_1330_count(res$warns, "gllvmTMB_aghq_ineligible"), 0L, info = nm
    )
    expect_identical(res$fit$opt$par, off$fit$opt$par, info = nm)
  }
})

test_that("#1330 rank selection compares Laplace fits, without the rescue", {
  skip_on_cran()
  dat <- .issue_1330_long(
    testthat::test_path("fixtures", "issue-1330-cell10-rep02.csv")
  )
  ## With these cells missing, d = 1 converges on Laplace and d = 2 does not.
  ## Rescuing d = 2 mixed two methods, so select_lv() refused to choose.
  dat$value[seq(1L, nrow(dat), 37L)] <- NA
  res <- .issue_1330_run(select_lv(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, family = zi_poisson(), unit = "site", d_max = 2
  ))
  expect_identical(res$fit$selected_d, 1L)
  expect_identical(unname(res$fit$engines), rep("Laplace", 2L))
  expect_identical(.issue_1330_rescues(res$msgs), 0L)
})

test_that("#1330 latent(d = \"auto\") does not use the rescue either", {
  skip_on_cran()
  dat <- .issue_1330_small()
  ## Every rank hits the iteration cap, so there is nothing to choose from.
  res <- .issue_1330_run(tryCatch(
    .issue_1330_capped(
      value ~ 0 + trait + latent(0 + trait | site, d = "auto", unique = FALSE), dat
    ),
    gllvmTMB_select_lv_no_eligible_fit = function(e) e
  ))
  expect_s3_class(res$fit, "gllvmTMB_select_lv_no_eligible_fit")
  expect_identical(.issue_1330_rescues(res$msgs), 0L)
  ## The switch is reset after the selection.
  expect_false(isTRUE(gllvmTMB:::.gllvmTMB_zi_rescue_state$off))
})

test_that("#1330 aghq = 9 is suggested only where it can run", {
  health <- list(
    convergence = 1L, min_random_curvature = 1e-5,
    objective = 100, max_gradient = 1e5
  )
  text <- function(...) {
    w <- tryCatch(
      gllvmTMB:::.gllvmTMB_warn_zi_nonconvergence(health, 17L, ...),
      warning = function(w) w
    )
    conditionMessage(w)
  }
  expect_match(text(suggest_aghq = TRUE), "aghq = 9")
  expect_false(grepl("aghq = 9", text()))
})
