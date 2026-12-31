## refs #1924: on an ordinal latent fit with convergence 0 and pdHess TRUE,
## tidy(fit, "fixed", conf.int = TRUE) returned finite Wald limits while
## confint(fit) returned an unbounded or half-bounded interval, including a
## finite profile limit of -17.8 beside an estimate of 0.006.
##
## The Laplace Hessian can be positive-definite on that ridge even though the
## profile falls below the fitted objective. Both Wald surfaces now return NA
## for those terms, matching the profile limits.

.issue1924_data <- function() {
  vals <- c(
    2L, 1L, 2L, 2L, 1L, 2L, 1L, 1L, 1L, 2L, 3L, 2L, 1L, 1L, 1L, 2L, 1L, 2L,
    1L, 2L, 1L, 2L, 2L, 1L, 1L, 2L, 1L, 2L, 2L, 1L,
    1L, 2L, 1L, 2L, 1L, 2L, 2L, 2L, 1L, 2L, 1L, 2L, 1L, 1L, 2L, 1L, 1L, 2L,
    2L, 3L, 2L, 2L, 1L, 3L, 1L, 1L, 3L, 1L, 2L, 2L
  )
  data.frame(
    unit = factor(rep(1:30, 2)),
    trait = factor(rep(c("a", "b"), each = 30)),
    value = vals
  )
}

.issue1924_fit <- function(family) {
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = .issue1924_data(),
    unit = "unit",
    family = family,
    control = gllvmTMBcontrol(n_init = 1L)
  )))
}

test_that("a profile that falls below the fit before the cutoff returns NA", {
  crit <- stats::qchisq(0.95, 1) / 2
  up <- seq(0.25, 3, by = 0.25)
  lo <- -c(0.25, 0.5, 0.75, 1, 2, 4, 8, 12, 16, 20)
  v_lo <- 100 + c(0.1, 0.4, 0.9, -1.5, -1.6, -1.0, 0.2, 1.2, 2.2, 3.0)
  prof <- data.frame(par = c(lo, 0, up), value = c(v_lo, 100, 100 + 0.5 * up^2))
  b <- gllvmTMB:::.profile_bounds(prof, mle_val = 100, mle_par = 0, crit = crit)
  expect_identical(b$lower_status, "below_fit")
  expect_true(is.na(b$lower))
  expect_identical(b$upper_status, "crossed")
  expect_equal(b$upper, stats::qnorm(0.975), tolerance = 1e-6)
})

test_that("a dip beyond the first cutoff crossing keeps the profile bound", {
  crit <- stats::qchisq(0.95, 1) / 2
  p <- seq(-3, 3, by = 0.25)
  v <- 100 + 0.5 * p^2
  v[p == -3] <- 98
  b <- gllvmTMB:::.profile_bounds(data.frame(par = p, value = v), 100, 0, crit)
  expect_identical(b$lower_status, "crossed")
  expect_equal(b$lower, -stats::qnorm(0.975), tolerance = 1e-6)
})

test_that("#1924 ordinal fits: tidy Wald limits and confint limits agree", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  for (fam in list(ordinal_logit(), ordinal_probit())) {
    fit <- .issue1924_fit(fam)
    expect_identical(fit$opt$convergence, 0L)
    expect_true(isTRUE(fit$sd_report$pdHess))

    expect_warning(
      td <- tidy(fit, "fixed", conf.int = TRUE),
      class = "gllvmTMB_wald_profile_below_fit"
    )
    expect_warning(
      ci_wald <- confint(fit, method = "wald"),
      class = "gllvmTMB_wald_profile_below_fit"
    )
    ci_profile <- suppressWarnings(confint(fit))

    expect_true(all(is.na(td$conf.low)) && all(is.na(td$conf.high)), info = fam$family)
    expect_true(all(is.na(td$std.error)), info = fam$family)
    expect_true(all(td$inference_status == "profile_below_fit"), info = fam$family)
    expect_equal(as.numeric(ci_wald[, 1L]), td$conf.low, info = fam$family)
    expect_equal(as.numeric(ci_wald[, 2L]), td$conf.high, info = fam$family)
    expect_true(all(is.na(ci_profile)), info = fam$family)
    expect_false(any(is.finite(ci_profile) & abs(ci_profile) > 10), info = fam$family)

    ## The old finite Wald limits must not reappear on either Wald surface.
    raw_se <- sqrt(diag(fit$sd_report$cov.fixed))[seq_len(nrow(td))]
    expect_true(all(is.finite(raw_se)), info = fam$family)
  }
})

test_that("#1924 ordinal fits: Wald limits named as b_fix[k] are NA too", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  for (fam in list(ordinal_logit(), ordinal_probit())) {
    fit <- .issue1924_fit(fam)
    targets <- profile_targets(fit)$parm
    bfix <- c("b_fix[1]", "b_fix[2]")
    expect_true(all(bfix %in% targets), info = fam$family)

    for (parm in list("b_fix[1]", "b_fix[2]", targets)) {
      expect_warning(
        ci <- suppressWarnings(
          confint(fit, parm = parm, method = "wald"),
          classes = "gllvmTMB_confint_unbounded"
        ),
        class = "gllvmTMB_wald_profile_below_fit"
      )
      expect_identical(rownames(ci), parm)
      expect_true(all(is.na(ci[rownames(ci) %in% bfix, ])), info = fam$family)
    }
  }
})

test_that("#1924 a single fixed effect, named b_fix, is withheld too", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  set.seed(1924)
  d <- data.frame(unit = factor(1:40), trait = factor("a"), value = stats::rnorm(40))
  fit <- suppressMessages(gllvmTMB(value ~ 0 + trait, data = d, unit = "unit"))
  expect_true("b_fix" %in% profile_targets(fit)$parm)
  ## Mark the only coefficient as below the fit; this checks the label mapping.
  testthat::local_mocked_bindings(
    .gllvmTMB_fixef_profile_below_fit = function(fit, level = 0.95) TRUE,
    .package = "gllvmTMB"
  )
  expect_warning(
    ci <- suppressWarnings(
      confint(fit, parm = "b_fix", method = "wald"),
      classes = "gllvmTMB_confint_unbounded"
    ),
    class = "gllvmTMB_wald_profile_below_fit"
  )
  expect_true(all(is.na(ci)))
})

test_that("a Gaussian fixed-effect Wald interval stays finite", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  set.seed(1924)
  d <- expand.grid(unit = factor(1:40), trait = factor(c("a", "b")))
  d$value <- stats::rnorm(nrow(d))
  fit <- suppressMessages(gllvmTMB(value ~ 0 + trait, data = d, unit = "unit"))
  td <- tidy(fit, "fixed", conf.int = TRUE)
  ci <- confint(fit, method = "wald")
  expect_true(all(is.finite(td$conf.low)) && all(is.finite(td$conf.high)))
  expect_equal(as.numeric(ci[, 1L]), td$conf.low, tolerance = 1e-8)
  expect_equal(as.numeric(ci[, 2L]), td$conf.high, tolerance = 1e-8)
  expect_false("inference_status" %in% names(td))

  ## The b_fix[k] route keeps the same finite limits.
  ci_k <- confint(fit, parm = c("b_fix[1]", "b_fix[2]"), method = "wald")
  expect_equal(unname(ci_k), unname(ci), tolerance = 1e-8)
})
