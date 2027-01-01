test_that("getResidualCor() uses link-residual scale for non-Gaussian traits (#1980)", {
  skip_on_cran()
  set.seed(42)
  Y <- matrix(stats::rbinom(30 * 4, 1, 0.35), 30, 4)
  colnames(Y) <- paste0("s", 1:4)
  df <- data.frame(site = 1:30, Y)

  fit <- suppressMessages(gllvmTMB(
    traits(s1, s2, s3, s4) ~ 1 + latent(1 | site, d = 1),
    data = df,
    unit = "site",
    family = binomial(),
    silent = TRUE
  ))
  expect_equal(fit$fit$convergence, 0L)

  R_legacy <- suppressMessages(getResidualCor(fit))
  R_ref <- suppressMessages(
    extract_Sigma(fit, level = "unit", part = "total", link_residual = "auto")
  )$R

  expect_false(all(R_legacy[upper.tri(R_legacy)] >= 1 - 1e-8))
  expect_equal(R_legacy, R_ref, tolerance = 1e-8)
})

test_that("tidy() sd_global and extract_Sigma_B() stay on the latent scale for binomial traits (#1980)", {
  skip_on_cran()
  set.seed(42)
  Y <- matrix(stats::rbinom(30 * 4, 1, 0.35), 30, 4)
  colnames(Y) <- paste0("s", 1:4)
  df <- data.frame(site = 1:30, Y)

  fit <- suppressMessages(gllvmTMB(
    traits(s1, s2, s3, s4) ~ 1 + latent(1 | site, d = 1),
    data = df,
    unit = "site",
    family = binomial(),
    silent = TRUE
  ))

  S_none <- suppressMessages(
    extract_Sigma(fit, level = "unit", part = "total", link_residual = "none")
  )$Sigma
  S_auto <- suppressMessages(getResidualCov(fit))
  ## The getter carries the logit link residual on the diagonal only.
  expect_equal(unname(diag(S_auto) - diag(S_none)), rep(pi^2 / 3, 4),
               tolerance = 1e-8)
  expect_equal(S_auto[upper.tri(S_auto)], S_none[upper.tri(S_none)],
               tolerance = 1e-10)

  rp <- suppressMessages(tidy(fit, effects = "ran_pars"))
  sd_global <- rp$estimate[startsWith(rp$term, "sd_global[")]
  expect_length(sd_global, 4L)
  expect_equal(sd_global, unname(sqrt(diag(S_none))), tolerance = 1e-8)
  S_B <- suppressWarnings(suppressMessages(extract_Sigma_B(fit)))$Sigma_B
  expect_equal(S_B, S_none, tolerance = 1e-10)
  expect_equal(suppressMessages(summary(fit))$Sigma_B$Sigma_B, S_none,
               tolerance = 1e-10)
})
