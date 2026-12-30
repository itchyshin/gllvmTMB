## A variance held exactly at its lower limit of zero has a positive gradient
## at a valid optimum. The convergence rule judges the gradient projected onto
## the optimiser's limits, so such a fit reads "boundary", and a fit that
## really failed still reads "not_converged".

test_that("the projected gradient drops only components held by a limit", {
  lower <- c(-Inf, 0, 0, 0, -Inf)
  upper <- c(Inf, Inf, Inf, Inf, 2)
  par <- c(1.5, 0, 0, 1e-6, 2)
  grad <- c(0.3, 4, -4, 4, -3)
  out <- .gllvmTMB_project_gradient(grad, par, lower, upper)
  ## 1: free. 2: on the lower limit, objective rises inward, so held.
  ## 3: on the lower limit but the objective falls inward, a real failure.
  ## 4: near the limit, not on it. 5: on the upper limit and held.
  expect_identical(out$gradient, c(0.3, 0, -4, 4, 0))
  expect_identical(out$active, c(2L, 5L))

  up <- .gllvmTMB_project_gradient(3, 2, -Inf, 2)
  expect_identical(up$gradient, 3)
  expect_identical(up$active, integer(0))

  ## Without limits nothing changes.
  free <- .gllvmTMB_project_gradient(grad, par, rep(-Inf, 5L), rep(Inf, 5L))
  expect_identical(free$gradient, grad)
  expect_identical(free$active, integer(0))

  ## A gradient that is not finite is passed on for the caller to report.
  bad <- .gllvmTMB_project_gradient(c(NA, 1), c(0, 0), c(0, 0), c(Inf, Inf))
  expect_identical(bad$gradient, c(NA, 1))
  expect_identical(bad$active, integer(0))
})

.proj_kernel_fit <- function(seed, n_kernel = 30L) {
  set.seed(seed)
  unit_id <- paste0("u", seq_len(n_kernel))
  K_phy <- 0.65^abs(outer(seq_len(n_kernel), seq_len(n_kernel), "-"))
  K_tip <- diag(n_kernel)
  dimnames(K_phy) <- dimnames(K_tip) <- list(unit_id, unit_id)
  Sigma_phy <- tcrossprod(c(0.65, 0.35)) + diag(c(0.3, 0.25))
  Sigma_tip <- tcrossprod(c(0.4, -0.5)) + diag(c(0.2, 0.35))
  V <- kronecker(K_phy, Sigma_phy) + kronecker(K_tip, Sigma_tip)
  y <- matrix(drop(t(chol(V)) %*% rnorm(n_kernel * 2L)), nrow = n_kernel, ncol = 2L)
  dat <- data.frame(
    unit = factor(rep(unit_id, each = 2L), levels = unit_id),
    trait = rep(c("trait_a", "trait_b"), times = n_kernel),
    value = as.vector(t(y))
  )
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait +
      kernel_latent(unit, K = K_phy, d = 1, name = "phy", unique = TRUE) +
      kernel_latent(unit, K = K_tip, d = 1, name = "tip", unique = TRUE),
    data = dat, trait = "trait", unit = "unit", cluster = "unit",
    known_sigma_eps = 0,
    control = gllvmTMBcontrol(n_init = 1, se = FALSE)
  )))
}

test_that("a kernel variance at its lower limit of zero reads boundary", {
  skip_on_cran()
  fit <- .proj_kernel_fit(19L)
  par <- fit$opt$par
  psi <- which(names(par) == "psi_kernel_variance")
  raw <- as.numeric(fit$tmb_obj$gr(par))
  at_zero <- psi[par[psi] == 0]
  ## The fixture: two Psi variances exactly at zero, each with a large positive
  ## raw gradient, and every other component small.
  expect_gte(length(at_zero), 1L)
  expect_true(all(raw[at_zero] > 1))
  expect_lt(max(abs(raw[-at_zero])), 1e-3)
  expect_identical(fit$opt$convergence, 0L)

  h <- fit$fit_health
  expect_identical(h$convergence_status, "boundary")
  expect_false(h$converged)
  expect_true(h$stationary_by_relative_gradient)
  expect_lt(h$max_gradient, 1e-3)
  expect_identical(unique(h$active_bounds), "psi_kernel_variance")
  expect_length(h$active_bounds, length(at_zero))
  expect_true("sd_kernel_diag" %in% h$boundary_params$name)
  expect_identical(fit$convergence_status, "boundary")

  ## The sanity report judges the same projected gradient.
  san <- NULL
  utils::capture.output(
    san <- suppressMessages(suppressWarnings(sanity_multi(fit)))
  )
  expect_lt(san$max_gradient, 1e-3)
})

test_that("a variance on its limit with the objective falling inward stays not_converged", {
  skip_on_cran()
  fit <- .proj_kernel_fit(7L)
  par <- fit$opt$par
  psi <- which(names(par) == "psi_kernel_variance")
  ## Seed 7 is an interior optimum: all four Psi variances are positive.
  expect_true(all(par[psi] > 1e-3))
  expect_identical(fit$fit_health$convergence_status, "converged")
  expect_identical(fit$fit_health$active_bounds, character(0))

  ## Put one variance on its limit by hand. The optimum is at a positive value,
  ## so the objective falls as the variance moves back into the allowed region:
  ## the gradient is negative and must still count.
  moved <- fit
  moved$opt$par[psi[1L]] <- 0
  raw <- as.numeric(moved$tmb_obj$gr(moved$opt$par))
  expect_lt(raw[psi[1L]], -1e-2)
  h <- .gllvmTMB_build_fit_health(moved)
  expect_identical(h$convergence_status, "not_converged")
  expect_identical(h$active_bounds, character(0))
  expect_gt(h$max_gradient, 1e-2)
})

test_that("a user limit that holds a parameter reads boundary, not converged", {
  skip_on_cran()
  set.seed(31L)
  dat <- data.frame(
    unit = factor(rep(1:40, each = 2L)),
    trait = factor(rep(c("a", "b"), times = 40L)),
    value = rnorm(80L, mean = rep(c(1, -1), times = 40L))
  )
  fit_once <- function(control) {
    suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait, data = dat, unit = "unit", silent = TRUE,
      control = control
    )))
  }
  free <- fit_once(gllvmTMBcontrol(n_init = 1L, se = FALSE))
  expect_identical(free$fit_health$convergence_status, "converged")
  expect_identical(free$fit_health$active_bounds, character(0))

  ## Hold the first trait mean one unit above its estimate.
  lower <- rep(-Inf, length(free$opt$par))
  lower[1L] <- unname(free$opt$par[1L]) + 1
  held <- fit_once(gllvmTMBcontrol(
    n_init = 1L, se = FALSE, optArgs = list(lower = lower)
  ))
  expect_equal(unname(held$opt$par[1L]), lower[1L])
  expect_gt(as.numeric(held$tmb_obj$gr(held$opt$par))[1L], 1)
  h <- held$fit_health
  expect_identical(h$convergence_status, "boundary")
  expect_identical(h$active_bounds, names(free$opt$par)[1L])
  expect_true(any(h$boundary_params$name == names(free$opt$par)[1L] &
                    h$boundary_params$kind == "other"))
})
