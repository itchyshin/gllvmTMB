# Check the named cli bullet directly so the terminal's arrow glyph is irrelevant.
expect_va_guidance <- function(expr, primary, hint) {
  err <- expect_error(expr, primary)
  expect_match(err$body[[">"]], hint, fixed = TRUE)
}

test_that("all VA interval routes check level before inspecting the fit", {
  routes <- list(
    .va_profile_ci, .va_wald_beta_ci, .va_wald_loadings_ci,
    .va_bootstrap_beta_ci, .va_bootstrap_loadings_ci,
    .va_sandwich_beta_ci, .va_sandwich_loadings_ci
  )
  invalid <- list(0, 1, -0.1, 1.2, NA, NA_real_, NaN, Inf, -Inf, "0.95",
                  c(0.9, 0.95), TRUE, numeric(), NULL)
  for (route in routes) {
    for (level in invalid) {
      expect_va_guidance(route(NULL, level = level),
                         "level.*must be a single number", "level = 0.95")
    }
    expect_va_guidance(route(NULL, level = 0.9), "recognised VA fit", "VA fit")
  }
})

test_that("sandwich controls must be finite positive numbers on every path", {
  invalid <- list(0, -0.1, NA, NA_real_, NaN, Inf, -Inf, "0.01",
                  c(0.01, 0.02), TRUE, numeric(), NULL)
  for (route in list(.va_r3_sandwich_information, .va_sandwich_beta_ci,
                     .va_sandwich_loadings_ci)) {
    for (value in invalid) {
      expect_va_guidance(route(NULL, step = value),
                         "step.*must be", "step = 1e-5")
      expect_va_guidance(route(NULL, grad_tol = value),
                         "grad_tol.*must be", "grad_tol = 1e-2")
    }
  }
  expect_va_guidance(.va_sandwich_beta_ci(NULL, step = 1L, grad_tol = 2),
                     "recognised VA fit", "VA fit")
})

test_that("VA fit and parameter errors point to a concrete repair", {
  fit <- list(objective = list(fn = identity, gr = identity),
              best = list(par = c(beta = 0, theta_rr = 1), objective = 0))
  expect_va_guidance(.va_profile_ci(fit, "missing"), "not found", "beta")
  expect_va_guidance(.va_profile_ci(fit, "beta", which = 2),
                     "out of range", "which = 1")
  expect_va_guidance(.va_profile_ci(fit, "theta_rr"), "only profiles", "beta")
  expect_va_guidance(.va_r3_infer_T_from_theta_rr(2, 2),
                     "recover an integer T", "rank")
  fit$best$par <- unname(fit$best$par)
  for (route in list(.va_wald_beta_ci, .va_wald_loadings_ci,
                     .va_bootstrap_beta_ci, .va_bootstrap_loadings_ci,
                     .va_sandwich_beta_ci, .va_sandwich_loadings_ci)) {
    expect_va_guidance(route(fit), "TMB parameter names", "original")
  }
  fit$status <- "failed_health_gate"
  expect_va_guidance(.va_profile_ci(fit, "beta"), "health gate", "n_starts")
})
