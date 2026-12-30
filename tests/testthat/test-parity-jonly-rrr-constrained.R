## Parity row jonly_rrr_constrained (GLLVModels.jl scorecard #1649, MISSING_IN_R).
## GLLVModels.jl fit_constrained_gllvm(Y; family = Poisson(), X = x1, K = 1)
## matches a concurrent latent term with lv = ~ x1 and no unique variance.
## fit_rrr_gllvm() is checked only at full rank (K = q = 1), where it
## matches a species-specific Poisson GLM with no latent term. Rank-deficient
## RRR (K < q) has no R twin: for Poisson, lv = ~ x takes a single
## untransformed numeric predictor, and even with several predictors the lv
## route keeps random latent noise, so it is not reduced-rank regression.
##
## Data: fixtures/gllvmjl-parity/data-xcov-poisson.csv (x1 only; five traits).
## Reference: fixtures/gllvmjl-parity/gen-rrr-constrained.jl, GLLVModels.jl
## main dc132ec95, Totoro, 2026-12-04 ~21:30 MT (Julia 1.12.6).
## Both fits converged on both sides (R 4.5.3, gllvmTMB c6a2bced7).
## Observed agreement: logLik differences < 5e-9, max absolute differences
## in trait effects and slopes < 2e-6, and shared covariance diagonals
## within 2e-5.
## Bands: 1e-4 absolute on logLik and each effect or coefficient, 1e-3
## relative max-abs on Lambda Lambda^T (as in test-gllvmjl-parity-fixtures.R).

jonly_rrr_constrained_ref <- list(
  traits = paste0("t", 1:5),
  constrained = list(
    loglik = -926.1699224830969,
    trait_effect = c(0.5455908971709288, -0.10345921261819187, 0.4008303621610098,
                     0.38236486027630956, -0.15747605223877326),
    lambda = c(-1.1563712964777653, 0.2192801684343095, -0.8495536270183883,
               -0.8104162871814413, 0.3337680075598841)
  ),
  rrr = list(
    loglik = -1087.64322691851,
    beta = c(0.979329112378383, 0.4444316027184523, 0.07411798369983517,
             0.7319264114954868, 0.22942487217870056),
    slope = c(0.6846106564776466, 0.27505975065290916, 0.6225112773068653,
              0.4451733840755435, 0.3383264764406437)
  )
)

test_that("gllvmTMB Poisson constrained fit matches GLLVModels.jl", {
  skip_on_cran()
  ref <- jonly_rrr_constrained_ref$constrained
  traits <- jonly_rrr_constrained_ref$traits
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-xcov-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait +
      latent(0 + trait | site, d = 1, unique = FALSE, lv = ~ x1),
    data = d, trait = "trait", unit = "site", family = poisson()
  ))
  expect_equal(fit$opt$convergence, 0)
  expect_lt(abs(as.numeric(logLik(fit)) - ref$loglik), 1e-4)

  ## Lambda B^T is invariant to the sign of the latent axis.
  effects <- suppressMessages(extract_lv_effects(fit, type = "trait_effect"))
  effects <- effects[order(as.character(effects$trait)), , drop = FALSE]
  expect_identical(as.character(effects$trait), traits)
  expect_identical(as.character(effects$predictor), rep("x1", length(traits)))
  estimate <- effects[["estimate"]]
  expect_true(is.numeric(estimate) && length(estimate) == length(traits) &&
                all(is.finite(estimate)))
  expect_lt(max(abs(estimate - ref$trait_effect)), 1e-4)

  LL_r <- unname(suppressMessages(
    extract_Sigma(fit, level = "unit", part = "shared")
  )$Sigma)
  LL_jl <- tcrossprod(ref$lambda)
  expect_identical(dim(LL_r), dim(LL_jl))
  expect_lt(max(abs(LL_r - LL_jl)) / max(abs(LL_jl)), 1e-3)
})

test_that("gllvmTMB Poisson trait GLM matches full-rank GLLVModels.jl RRR", {
  skip_on_cran()
  ref <- jonly_rrr_constrained_ref$rrr
  traits <- jonly_rrr_constrained_ref$traits
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-xcov-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + trait:x1,
    data = d, trait = "trait", unit = "site", family = poisson()
  ))
  expect_equal(fit$opt$convergence, 0)
  expect_lt(abs(as.numeric(logLik(fit)) - ref$loglik), 1e-4)

  ## The trait-specific slopes correspond to Lambda B^T.
  cf <- coef(fit)
  beta_r <- cf[paste0("trait", traits)]
  slope_r <- cf[paste0("trait", traits, ":x1")]
  expect_false(anyNA(beta_r))
  expect_false(anyNA(slope_r))
  expect_lt(max(abs(unname(beta_r) - ref$beta)), 1e-4)
  expect_lt(max(abs(unname(slope_r) - ref$slope)), 1e-4)
})
