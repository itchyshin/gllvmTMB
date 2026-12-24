## Wave 7B (W7G-07): when the fitted report succeeded but a perturbed
## report errored, .phylo_signal_jacobian() left that column at its
## initialised zero, so the Wald variance J V J' treated an unknown
## derivative as exactly zero and could return finite (even zero-width)
## bounds. It now retries with a backward step and marks the column NA
## when no derivative can be formed.

mock_fit <- function(report) {
  list(tmb_obj = list(env = list(last.par.best = 0, random = integer(0)),
                      report = report))
}

test_that("a failed perturbed report gives an NA derivative, not zero", {
  fit <- mock_fit(function(p) {
    stopifnot(p == 0)
    list(sd_phy_diag = 1, sd_q = 1)
  })
  jac <- gllvmTMB:::.phylo_signal_jacobian(fit, T = 1L)
  expect_equal(jac$H2, 0.5)
  expect_true(is.na(jac$J[1, 1]))
  ## J V J' is then NA, so the Wald interval is withheld.
  v <- as.numeric(crossprod(jac$J[1, ], diag(1) %*% jac$J[1, ]))
  expect_false(is.finite(v))
})

test_that("a failed forward report falls back to a backward difference", {
  ## H2(p) = e^{2p} / (e^{2p} + 1); dH2/dp at p = 0 is 1/2.
  fit <- mock_fit(function(p) {
    if (p > 0) stop("forward step outside the valid region")
    list(sd_phy_diag = exp(p), sd_q = 1)
  })
  jac <- gllvmTMB:::.phylo_signal_jacobian(fit, T = 1L)
  expect_equal(jac$J[1, 1], 0.5, tolerance = 1e-4)
})

test_that("the central difference is used when every report succeeds", {
  fit <- mock_fit(function(p) list(sd_phy_diag = exp(p), sd_q = 1))
  jac <- gllvmTMB:::.phylo_signal_jacobian(fit, T = 1L)
  expect_equal(jac$J[1, 1], 0.5, tolerance = 1e-8)
})

test_that("a failed backward report falls back to a forward difference", {
  fit <- mock_fit(function(p) {
    if (p < 0) stop("backward step outside the valid region")
    list(sd_phy_diag = exp(p), sd_q = 1)
  })
  jac <- gllvmTMB:::.phylo_signal_jacobian(fit, T = 1L)
  expect_equal(jac$J[1, 1], 0.5, tolerance = 1e-4)
})
