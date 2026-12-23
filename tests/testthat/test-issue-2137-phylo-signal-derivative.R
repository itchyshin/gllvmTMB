## #2137: a fixed forward step on H^2 gave a huge derivative when a loading was
## near zero and the trait SDs were tiny.

mock_phylo_signal_fit <- function(par, report) {
  list(tmb_obj = list(env = list(last.par.best = par), report = report))
}

test_that("the H^2 derivative is exact for loadings at and near zero", {
  for (s in c(1e-6, 1e-3, 0.5)) {
    for (a in c(0, 1e-7, 1e-3, 0.4)) {
      fit <- mock_phylo_signal_fit(a, function(p) {
        list(Lambda_phy = matrix(p), sd_phy_diag = s, sd_q = s)
      })
      ## H2(a) = (a^2 + s^2) / (a^2 + 2 s^2).
      exact <- 2 * a * s^2 / (a^2 + 2 * s^2)^2
      expect_equal(
        gllvmTMB:::.phylo_signal_jacobian(fit, 1L)$J[1, 1], exact,
        tolerance = 1e-7
      )
    }
  }
})

test_that("the H^2 Jacobian matches the hand-derived one with every component", {
  ## Two traits, unit = cluster: Lambda_phy, sd_phy_diag, Lambda_B, sd_B.
  par <- c(0.8, -0.3, log(0.5), log(0.7), 0.4, 0.6, log(0.9), log(0.2))
  fit <- mock_phylo_signal_fit(par, function(p) {
    list(
      Lambda_phy = matrix(p[1:2]), sd_phy_diag = exp(p[3:4]),
      Lambda_B = matrix(p[5:6]), sd_B = exp(p[7:8])
    )
  })
  fit$unit_col <- "species"
  fit$cluster_col <- "species"
  P <- par[1:2]^2 + exp(2 * par[3:4])
  N <- par[5:6]^2 + exp(2 * par[7:8])
  exact <- cbind(
    diag(2 * par[1:2] * N), diag(2 * exp(2 * par[3:4]) * N),
    diag(-2 * par[5:6] * P), diag(-2 * exp(2 * par[7:8]) * P)
  ) / (P + N)^2
  jac <- gllvmTMB:::.phylo_signal_jacobian(fit, 2L)
  expect_equal(jac$H2, P / (P + N))
  expect_equal(jac$J, exact, tolerance = 1e-8)

  ## Site-level components stay out of a species-level H^2.
  fit$unit_col <- "site"
  jac <- gllvmTMB:::.phylo_signal_jacobian(fit, 2L)
  expect_equal(jac$H2, c(1, 1))
  expect_equal(jac$J, matrix(0, 2L, 8L))
})
