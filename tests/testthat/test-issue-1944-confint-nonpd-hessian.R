## Issue #1944: confint() must not return Wald limits, or profile limits
## without a word, when the Hessian is not positive-definite.

test_that("direct Wald targets are NA and profiles warn when pdHess is FALSE", {
  skip_on_cran()
  set.seed(99)
  sim <- simulate_unit_trait(
    n_units = 18, n_obs_per_unit = 2, n_traits = 2,
    Lambda_B = matrix(c(0.8, 0.6), ncol = 1), psi_B = 0.3, sigma2_eps = 0.3
  )
  good <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = sim$data, unit = "unit"
  )))
  expect_true(good$sd_report$pdHess)
  bad <- good
  bad$sd_report$pdHess <- FALSE
  term <- tidy(good, "fixed")$term[[1L]]

  for (parm in c("b_fix[1]", "sigma_eps", "Lambda_B_packed[2]")) {
    expect_no_warning(ok <- confint(good, parm = parm, method = "wald"))
    expect_true(all(is.finite(ok)))
    ## confint() also gives its general warning about missing limits.
    suppressWarnings(expect_warning(
      ci <- confint(bad, parm = parm, method = "wald"),
      class = "gllvmTMB_wald_nonpd_hessian"
    ))
    expect_true(all(is.na(ci)))
    expect_equal(dimnames(ci), dimnames(ok))
  }

  for (parm in c(term, "b_fix[1]", "sigma_eps")) {
    expect_no_warning(ok <- confint(good, parm = parm, method = "profile"))
    expect_warning(
      ci <- confint(bad, parm = parm, method = "profile"),
      class = "gllvmTMB_profile_nonpd_hessian"
    )
    expect_true(all(is.finite(ci)))
    expect_equal(ci, ok)
  }
})
