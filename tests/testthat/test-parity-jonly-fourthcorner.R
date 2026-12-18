## Parity row jonly_fourthcorner (GLLVModels.jl scorecard #1649, MISSING_IN_R).
## GLLVModels.jl fit_fourthcorner_gllvm(Y; family = Poisson(), Xenv, TR, K = 1)
## has an R twin already: use per-trait intercepts and the fixed interactions
## x1:tr1 and x2:tr1, with tr1 the per-species trait, and one latent variable.
##
## Data: fixtures/gllvmjl-parity/data-xcov-poisson.csv (x1, x2; five traits).
## Reference: fixtures/gllvmjl-parity/gen-fourthcorner.jl, GLLVModels.jl main
## dc132ec95, Totoro, 2026-12-04 21:15 MT (Julia 1.12.6). Both sides converged.
## Observed agreement: R logLik() printed -930.1451, the max |C diff| was
## about 6e-6, and the max-abs on Lambda Lambda^T was about 1e-5.
## Bands: 1e-4 on logLik and each C coefficient, 1e-3 relative max-abs on
## Lambda Lambda^T (logLik and covariance follow test-gllvmjl-parity-fixtures.R).

jonly_fourthcorner_ref <- list(
  loglik = -930.1450824218962,
  C = c(`x1:tr1` = 0.04210097492083338, `x2:tr1` = -0.10526472334010172),
  lambda = c(-1.3472251285238883, 0.24694728352584705, -0.9460869502992193,
             -0.8562077439194933, 0.45452145839794705)
)

test_that("gllvmTMB Poisson fourth-corner fit matches GLLVModels.jl", {
  skip_on_cran()
  ref <- jonly_fourthcorner_ref
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-xcov-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  tr1 <- c(t1 = -1, t2 = -0.5, t3 = 0, t4 = 0.5, t5 = 1)
  d$tr1 <- tr1[as.character(d$trait)]
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + x1:tr1 + x2:tr1 + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson()
  ))
  expect_equal(fit$opt$convergence, 0)
  expect_lt(abs(as.numeric(logLik(fit)) - ref$loglik), 1e-4)

  ## model.matrix() may spell an interaction either way (it gives "tr1:x2").
  cf <- coef(fit)
  names(cf) <- sub("^tr1:(x[12])$", "\\1:tr1", names(cf))
  expect_identical(anyDuplicated(names(cf)), 0L)
  C_r <- cf[names(ref$C)]
  expect_false(anyNA(C_r))
  expect_lt(max(abs(unname(C_r) - unname(ref$C))), 1e-4)

  LL_r <- unname(suppressMessages(
    extract_Sigma(fit, level = "unit", part = "shared")
  )$Sigma)
  LL_jl <- tcrossprod(ref$lambda)
  expect_identical(dim(LL_r), dim(LL_jl))
  expect_lt(max(abs(LL_r - LL_jl)) / max(abs(LL_jl)), 1e-3)
})
