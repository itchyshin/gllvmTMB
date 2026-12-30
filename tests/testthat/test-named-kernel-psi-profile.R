make_psi_profile_fit <- function(boundary = FALSE) {
  theta <- c(0.2, 0.3, if (boundary) 0 else 0.5, 0.7)
  par <- setNames(c(theta, 0), c(rep("psi_kernel_variance", 4), "b_fix"))
  fn <- function(p) {
    delta <- unname(p[1:4]) - theta
    8 * sum(delta^2) + (p[5] - delta[3])^2
  }
  gr <- function(p) {
    delta <- unname(p[1:4]) - theta
    coupled <- unname(p[5]) - delta[3]
    g <- 16 * delta
    g[3] <- g[3] - 2 * coupled
    c(g, 2 * coupled)
  }
  structure(
    list(
      tmb_data = list(use_exact_pair_marginal = 1L, trait_names = c("a", "b")),
      opt = list(par = par, objective = fn(par), convergence = 0L),
      tmb_obj = list(par = par, fn = fn, gr = gr),
      kernel_levels = list(name = c("phy", "tip"))
    ),
    class = "gllvmTMB_multi"
  )
}

test_that("named Psi profiling selects the tier-major coordinate and reoptimizes nuisance parameters", {
  fit <- make_psi_profile_fit()
  ci <- confint(
    fit,
    parm = "Psi_kernel",
    method = "profile",
    kernel = "tip",
    trait = "a"
  )
  expect_identical(ci$estimate, 0.5)
  expect_identical(c(ci$lower_status, ci$upper_status), rep("crossing", 2))
  expect_equal(
    c(ci$lower, ci$upper),
    0.5 + c(-1, 1) * sqrt(qchisq(.95, 1) / 16),
    tolerance = 0.002
  )
  expect_error(
    confint(
      fit,
      parm = "Psi_kernel",
      method = "profile",
      kernel = "unknown",
      trait = "a"
    ),
    "one valid kernel and trait"
  )
  names(fit$tmb_obj$par)[1] <- "different"
  expect_error(
    confint(
      fit,
      parm = "Psi_kernel",
      method = "profile",
      kernel = "tip",
      trait = "a"
    ),
    "ordered direct Psi block"
  )
})

test_that("a boundary profile retains zero and finds the upper likelihood-ratio crossing", {
  fit <- make_psi_profile_fit(boundary = TRUE)
  ci <- confint(
    fit,
    parm = "Psi_kernel",
    method = "profile",
    kernel = "tip",
    trait = "a"
  )
  expect_identical(ci$lower, 0)
  expect_identical(ci$lower_status, "zero_boundary")
  expect_identical(ci$upper_status, "crossing")
  expect_equal(ci$upper, sqrt(qchisq(.95, 1) / 16), tolerance = 0.002)
})

test_that("an unresolved crossing and optimizer failure have different outcomes", {
  flat <- gllvmTMB:::.psi_profile_limit(0, 1, function(x) 0, 3.84, budget = 2)
  failure <- gllvmTMB:::.psi_profile_limit(0, 1, function(x) NA_real_, 3.84)
  expect_identical(flat, list(value = NA_real_, status = "unresolved"))
  expect_identical(
    failure,
    list(value = NA_real_, status = "optimizer_failure")
  )
})
