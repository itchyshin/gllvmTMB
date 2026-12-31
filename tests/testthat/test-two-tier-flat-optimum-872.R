## Diagnostic for issue #872 — flat two-tier Laplace surface at large response scale.
##
## Split from #851: start values are scale-aware, but a nested B+W gaussian fit can
## still stop with a scaled gradient that looks tight while a strictly lower nll
## exists one k = 1 re-parameterisation away. This test only measures that gap.
## The decision of 25 Oct 2026 on #872 is to add an absolute-gradient or polish
## step to the two-tier fit. The step is opt-in,
## gllvmTMBcontrol(newton_polish = TRUE): with it the gap (0.01 without it) goes
## to zero, and by default the fit is the optimiser's own (refs #872).

test_that("two-tier gaussian oracle gap at k = 5000 (refs #872 diagnostic)", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE)

  probe <- .issue_872_oracle_probe(k = 5000, newton_polish = TRUE)

  expect_match(probe$message_k, "Newton polish accepted")
  expect_equal(probe$convergence_k1, 0L)
  expect_gt(probe$nll_gap, -1e-3)
  expect_lt(probe$nll_gap, 1e-3)
  expect_lt(probe$rel_par_dist, 0.05)
  expect_lt(probe$max_grad_oracle, 1e-3)
})

test_that("the two-tier polish is off by default (refs #872)", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE)
  expect_false(gllvmTMBcontrol()$newton_polish)
  expect_error(gllvmTMBcontrol(newton_polish = NA), "newton_polish")

  off <- .issue_872_oracle_probe(k = 5000)
  on <- .issue_872_oracle_probe(k = 5000, newton_polish = TRUE)
  expect_no_match(off$message_k, "Newton polish")
  ## The gap the optimiser leaves on main stays unless the polish is asked for.
  expect_gt(off$nll_gap, 1e-3)
  expect_lt(off$nll_gap, 0.05)
  expect_lt(on$objective_k, off$objective_k)
})

test_that("the two-tier polish leaves good fits and collapsed SDs alone (refs #872)", {
  ## A quadratic in b plus a standard deviation that has collapsed to zero.
  obj <- list(
    fn = function(p) (p[[1L]] - 100)^2 / 200 + exp(2 * p[[2L]]),
    gr = function(p) c((p[[1L]] - 100) / 100, 2 * exp(2 * p[[2L]]))
  )
  ## Far from the optimum: the coefficient moves, the collapsed log SD does not.
  out <- gllvmTMB:::.gllvmTMB_newton_polish(obj, c(b_fix = 60, theta_diag_B = -6))
  expect_equal(out$par[["b_fix"]], 100, tolerance = 1e-4)
  expect_identical(out$par[["theta_diag_B"]], -6)
  ## Scaled gradient below the limit, and predicted gain below the limit.
  expect_null(gllvmTMB:::.gllvmTMB_newton_polish(
    obj, c(b_fix = 99.99, theta_diag_B = -6)
  ))
  expect_null(gllvmTMB:::.gllvmTMB_newton_polish(
    obj, c(b_fix = 99.9, theta_diag_B = -6)
  ))
})
