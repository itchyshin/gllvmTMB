## Diagnostic for issue #872 — flat two-tier Laplace surface at large response scale.
##
## Split from #851: start values are scale-aware, but a nested B+W gaussian fit can
## still stop with a scaled gradient that looks tight while a strictly lower nll
## exists one k = 1 re-parameterisation away. This test only measures that gap.
## The decision of 25 Oct 2026 on #872 is to add an absolute-gradient or polish
## step to the two-tier fit. The Newton polish brings the gap (0.01 without it)
## to zero (refs #872).

test_that("two-tier gaussian oracle gap at k = 5000 (refs #872 diagnostic)", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE)

  probe <- .issue_872_oracle_probe(k = 5000)

  expect_equal(probe$convergence_k1, 0L)
  expect_gt(probe$nll_gap, -1e-3)
  expect_lt(probe$nll_gap, 1e-3)
  expect_lt(probe$rel_par_dist, 0.05)
  expect_lt(probe$max_grad_oracle, 1e-3)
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
