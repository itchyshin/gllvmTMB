## Parity row jonly_aghq (GLLVModels.jl scorecard #1649, MISSING_IN_R).
## GLLVModels.jl fit_poisson_gllvm(Y; K = 1, aghq = k) has an R twin already:
## gllvmTMB(..., control = gllvmTMBcontrol(aghq = k, aghq_ridge = Inf)).
## aghq_ridge = Inf turns off gllvmTMB's default loading ridge (aghq_ridge = 2),
## which GLLVModels.jl does not use. With the ridge on, logLik() is the
## unpenalised likelihood at a penalised point and differs by about 1e-3.
##
## Data: fixtures/gllvmjl-parity/data-poisson.csv (p = 5, n = 100).
## Reference: fixtures/gllvmjl-parity/gen-aghq-poisson.jl, GLLVModels.jl main
## dc132ec95, Totoro, 2026-12-04. Both sides converged with integration = aghq.
## Observed agreement on the Studio: |logLik diff| 3.8e-7 (k = 5) and 1e-10 (k = 9).
## Bands follow test-gllvmjl-parity-fixtures.R: 1e-4 on logLik, 1e-3 relative
## max-abs on Lambda Lambda^T.

jonly_aghq_ref <- list(
  k5 = list(
    loglik = -890.561665135689,
    lambda = c(0.934552356940688, -0.7558647655401338, 0.5511468467438346,
               0.46265408608486275, -0.634875939574586)
  ),
  k9 = list(
    loglik = -890.5655391189622,
    lambda = c(0.9352453513799928, -0.7563267290057918, 0.5515852211692561,
               0.46303745628962817, -0.6352838216998455)
  )
)

for (k in c(5L, 9L)) {
  local({
    k <- k
    test_that(sprintf("gllvmTMB AGHQ (k = %d, no ridge) matches GLLVModels.jl", k), {
      skip_on_cran()
      ref <- jonly_aghq_ref[[sprintf("k%d", k)]]
      d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-poisson.csv"))
      d$site <- factor(d$site)
      d$trait <- factor(d$trait)
      fit <- suppressMessages(gllvmTMB(
        y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
        data = d, trait = "trait", unit = "site", family = poisson(),
        control = gllvmTMBcontrol(aghq = k, aghq_ridge = Inf)
      ))
      expect_true(isTRUE(fit$aghq$converged))
      expect_lt(abs(as.numeric(logLik(fit)) - ref$loglik), 1e-4)
      LL_r <- unname(suppressMessages(
        extract_Sigma(fit, level = "unit", part = "shared")
      )$Sigma)
      LL_jl <- tcrossprod(ref$lambda)
      expect_lt(max(abs(LL_r - LL_jl)) / max(abs(LL_jl)), 1e-3)
    })
  })
}
