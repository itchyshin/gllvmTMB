## refs #1924: confint(fit) (profile) gave NA limits, and one finite limit far
## from the estimate, next to finite Wald limits on a fit labelled converged
## with a positive-definite Hessian.
##
## Cause: two ordinal traits with one observation per unit and one latent
## factor. Only intercept / sqrt(1 + loading^2) is identified, so the exact
## likelihood is flat along a ridge (smallest eigenvalue of the exact Hessian
## about 7e-6; exact profile deviance below 0.7 out to |intercept| = 16, against
## a cutoff of 1.92). The Laplace objective is not flat there: it drops into a
## second basin below the fitted value, and the old code read a later climb
## back through the cutoff as a limit (-17.8 for an estimate of 0.006).

mk_prof_1924 <- function(p, v) data.frame(par = p, value = v)

test_that("a trace that falls below the fit before the cutoff gives NA, not a far crossing", {
  crit <- stats::qchisq(0.95, 1) / 2
  up <- seq(0.25, 3, by = 0.25)
  ## Lower side: climbs to 0.9, drops 1.5 below the fit, then climbs through
  ## the cutoff far from the estimate. Upper side: an ordinary quadratic.
  lo <- -c(0.25, 0.5, 0.75, 1, 2, 4, 8, 12, 16, 20)
  v_lo <- 100 + c(0.1, 0.4, 0.9, -1.5, -1.6, -1.0, 0.2, 1.2, 2.2, 3.0)
  b <- gllvmTMB:::.profile_bounds(
    mk_prof_1924(c(lo, 0, up), c(v_lo, 100, 100 + 0.5 * up^2)),
    mle_val = 100, mle_par = 0, crit = crit
  )
  expect_identical(b$lower_status, "below_fit")
  expect_true(is.na(b$lower))
  expect_identical(b$upper_status, "crossed")
  expect_equal(b$upper, stats::qnorm(0.975), tolerance = 1e-6)
})

test_that("a dip beyond the first crossing, or within the margin, keeps the bound", {
  crit <- stats::qchisq(0.95, 1) / 2
  p <- seq(-3, 3, by = 0.25)
  v <- 100 + 0.5 * p^2
  ## Beyond the crossing at -1.96: the bound near the estimate stands.
  v_far <- v
  v_far[p == -3] <- 98
  b <- gllvmTMB:::.profile_bounds(mk_prof_1924(p, v_far), 100, 0, crit)
  expect_identical(b$lower_status, "crossed")
  expect_equal(b$lower, -stats::qnorm(0.975), tolerance = 1e-6)
  ## An ordinary fit misses its optimum by a tiny amount: not below the fit.
  v_tiny <- v
  v_tiny[p == -0.25] <- 100 - 1e-4
  b2 <- gllvmTMB:::.profile_bounds(mk_prof_1924(p, v_tiny), 100, 0, crit)
  expect_identical(b2$lower_status, "crossed")
  ## Just past the margin of 5% of the cutoff.
  v_past <- v
  v_past[p == -0.25] <- 100 - 0.051 * crit
  b3 <- gllvmTMB:::.profile_bounds(mk_prof_1924(p, v_past), 100, 0, crit)
  expect_identical(b3$lower_status, "below_fit")
})

test_that("the confint() warning gives the reason for each NA profile limit and names Wald", {
  mat <- matrix(c(NA, -1, 0.2, NA, NA, 2), nrow = 3,
                dimnames = list(c("a", "b", "c"), c("2.5 %", "97.5 %")))
  status <- data.frame(
    lower = c("below_fit", "crossed", "crossed"),
    upper = c("asymptotic", "truncated", "crossed"),
    stringsAsFactors = FALSE
  )
  ## `Inf` from a flat side is returned as NA, as before.
  mat["a", 2] <- Inf
  w <- NULL
  out <- withCallingHandlers(
    gllvmTMB:::.confint_warn_unbounded(mat, status),
    gllvmTMB_confint_unbounded = function(cnd) {
      w <<- conditionMessage(cnd)
      invokeRestart("muffleWarning")
    }
  )
  expect_true(is.na(out["a", 2]))
  w <- gsub("\\s+", " ", w)
  expect_match(w, "could not find 3 profile limits for terms \"a\" and \"b\"", fixed = TRUE)
  expect_match(w, "\"a\": the profile likelihood is flat on that side", fixed = TRUE)
  expect_match(w, "\"a\": the profile reached a lower objective than the fitted model", fixed = TRUE)
  expect_match(w, "\"b\": the search stopped", fixed = TRUE)
  expect_match(w, "method = \"wald\"", fixed = TRUE)
  expect_no_match(w, "\"c\"", fixed = TRUE)
  ## Without profile statuses (the Wald route) the earlier wording stays.
  expect_warning(
    gllvmTMB:::.confint_warn_unbounded(mat),
    "unbounded or missing interval limits",
    class = "gllvmTMB_confint_unbounded"
  )
})

test_that("#1924 data: profile limits are NA with the reason, and so are the Wald limits", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  vals <- c(
    2L, 1L, 2L, 2L, 1L, 2L, 1L, 1L, 1L, 2L, 3L, 2L, 1L, 1L, 1L, 2L, 1L, 2L,
    1L, 2L, 1L, 2L, 2L, 1L, 1L, 2L, 1L, 2L, 2L, 1L,
    1L, 2L, 1L, 2L, 1L, 2L, 2L, 2L, 1L, 2L, 1L, 2L, 1L, 1L, 2L, 1L, 1L, 2L,
    2L, 3L, 2L, 2L, 1L, 3L, 1L, 1L, 3L, 1L, 2L, 2L
  )
  df <- data.frame(
    unit = factor(rep(1:30, 2)),
    trait = factor(rep(c("a", "b"), each = 30)),
    value = vals
  )
  for (fam in list(ordinal_logit(), ordinal_probit())) {
    set.seed(301L)
    fit <- suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df, unit = "unit", family = fam,
      control = gllvmTMBcontrol(n_init = 1L)
    )))
    expect_identical(fit$opt$convergence, 0L)
    expect_true(fit$sd_report$pdHess)
    w <- NULL
    ci <- withCallingHandlers(
      confint(fit),
      gllvmTMB_confint_unbounded = function(cnd) {
        w <<- conditionMessage(cnd)
        invokeRestart("muffleWarning")
      }
    )
    ## The default method is still the profile; no limit is a far crossing.
    expect_true(all(is.na(ci)), info = fam$family)
    w <- gsub("\\s+", " ", w)
    expect_match(w, "reached a lower objective than the fitted model", fixed = TRUE)
    expect_match(w, "flat along a ridge", fixed = TRUE)
    expect_match(w, "method = \"wald\"", fixed = TRUE)
    ## The profile really does fall below the fit: by more than 1 unit.
    prof <- gllvmTMB:::.tmbprofile_quiet(
      fit$tmb_obj, name = 2L, ystep = 0.5,
      ytol = gllvmTMB:::.profile_ytol(0.95), trace = FALSE
    )
    expect_lt(min(prof[[2L]]) - fit$opt$objective, -1)
    insp <- suppressMessages(suppressWarnings(
      confint_inspect(fit, parm = profile_targets(fit)$parm[[2L]])
    ))
    expect_true("below_fit" %in% insp$diagnostics, info = fam$family)
    expect_false("no_lower_crossing" %in% insp$diagnostics, info = fam$family)
    ## Changed with the maintainer's decision on #1924: the Wald limits used to
    ## stay finite here. They are now NA on rows where the profile fell below
    ## the fit, so the two methods do not disagree.
    expect_warning(
      wald <- confint(fit, method = "wald"),
      class = "gllvmTMB_wald_profile_below_fit"
    )
    expect_true(all(is.na(wald)), info = fam$family)
  }
})
