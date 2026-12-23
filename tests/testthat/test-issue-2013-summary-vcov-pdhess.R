## Issue #2013: summary(), vcov() and fixed-effect Wald confint() must match
## tidy() when pdHess is FALSE.

.issue_2013_fit <- function() {
  set.seed(99)
  sim <- simulate_unit_trait(
    n_units = 18,
    n_obs_per_unit = 1,
    n_traits = 2,
    Lambda_B = matrix(c(0.4, 0.4), ncol = 1),
    psi_B = 0.3,
    sigma2_eps = 0.3
  )
  suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = sim$data,
    unit = "unit"
  )))
}

## The same finite covariance with pdHess set by hand, so the cases do not
## depend on what the optimiser returns.
.issue_2013_pair <- function() {
  fit <- .issue_2013_fit()
  fit$sd_report$cov.fixed[] <- diag(0.04, nrow(fit$sd_report$cov.fixed))
  good <- bad <- fit
  good$sd_report$pdHess <- TRUE
  bad$sd_report$pdHess <- FALSE
  list(good = good, bad = bad)
}

test_that("summary() withholds Wald SEs with a warning when pdHess is FALSE", {
  skip_on_cran()
  fits <- .issue_2013_pair()
  expect_true(all(is.na(tidy(fits$bad)$std.error)))
  expect_warning(
    s <- summary(fits$bad),
    class = "gllvmTMB_wald_nonpd_hessian"
  )
  expect_true(all(is.na(s$fixef$Std.Err)))
  expect_true(all(is.finite(s$fixef$Estimate)))
  expect_false(s$se_status$available)
  expect_output(print(s), "pdHess = FALSE", fixed = TRUE)

  expect_no_warning(
    ok <- summary(fits$good),
    class = "gllvmTMB_wald_nonpd_hessian"
  )
  expect_true(all(is.finite(ok$fixef$Std.Err)))
  expect_true(ok$se_status$available)
})

test_that("vcov() returns NA with a warning when pdHess is FALSE", {
  skip_on_cran()
  fits <- .issue_2013_pair()
  expect_warning(V <- vcov(fits$bad), class = "gllvmTMB_wald_nonpd_hessian")
  expect_equal(attr(V, "inference_status"), "non_positive_definite_hessian")
  expect_true(all(is.na(V)))

  expect_no_warning(V_ok <- vcov(fits$good))
  expect_equal(dimnames(V), dimnames(V_ok))
  expect_true(all(is.finite(V_ok)))
})

test_that("fixed-effect Wald confint() is NA with a warning when pdHess is FALSE", {
  skip_on_cran()
  fits <- .issue_2013_pair()
  ## confint() also gives its general warning about missing limits.
  suppressWarnings(expect_warning(
    ci <- confint(fits$bad, method = "wald"),
    class = "gllvmTMB_wald_nonpd_hessian"
  ))
  expect_true(all(is.na(ci)))
  ## A `b_fix[k]` label is the same fixed effect.
  suppressWarnings(expect_warning(
    ci_label <- confint(fits$bad, parm = "b_fix[1]", method = "wald"),
    class = "gllvmTMB_wald_nonpd_hessian"
  ))
  expect_true(all(is.na(ci_label)))

  expect_no_warning(ci_ok <- confint(fits$good, method = "wald"))
  expect_equal(dimnames(ci), dimnames(ci_ok))
  expect_true(all(is.finite(ci_ok)))
  expect_true(all(is.finite(
    confint(fits$good, parm = "b_fix[1]", method = "wald")
  )))
})
