## Parity row jonly_va (GLLVModels.jl scorecard #1649, MISSING_IN_R).
## GLLVModels.jl fit_poisson_gllvm_va(Y; K = 1) has an R twin already:
## gllvmTMB(..., family = poisson(), control = gllvmTMBcontrol(integration = "va")).
## Julia's loglik is the ELBO; in R use -fit$score$negative_elbo_gh, not logLik().
## Use getLoadings() because extract_Sigma() does not support VA fits.
##
## Data: fixtures/gllvmjl-parity/data-poisson.csv (p = 5, n = 100).
## Reference: fixtures/gllvmjl-parity/gen-va.jl, GLLVModels.jl main dc132ec95,
## Totoro, 2026-12-04 21:15 MT (Julia 1.12.6). Both sides converged.
## Observed agreement: |ELBO diff| 5.4e-9 and max-abs on Lambda Lambda^T 2.5e-6.
## H = 61 gave the same ELBO to printed precision as the default H = 7.
## Bands follow test-gllvmjl-parity-fixtures.R: 1e-4 on ELBO, 1e-3 relative
## max-abs on Lambda Lambda^T.

jonly_va_ref <- list(
  elbo = -890.7267516482528,
  lambda = c(-0.9311564794078444, 0.7569556579964235, -0.5504413104541489,
             -0.46244157165729144, 0.63565551099612)
)

test_that("gllvmTMB Poisson VA matches GLLVModels.jl", {
  skip_on_cran()
  ref <- jonly_va_ref
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson(),
    control = gllvmTMBcontrol(integration = "va")
  ))
  expect_equal(fit$diagnostics$convergence, 0)
  expect_identical(fit$status, "healthy")
  elbo <- fit[["score"]][["negative_elbo_gh"]]
  expect_true(is.numeric(elbo) && length(elbo) == 1L && is.finite(elbo))
  expect_lt(abs(-elbo - ref$elbo), 1e-4)
  LL_r <- tcrossprod(as.matrix(getLoadings(fit)))
  LL_jl <- tcrossprod(ref$lambda)
  expect_identical(dim(LL_r), dim(LL_jl))
  expect_lt(max(abs(LL_r - LL_jl)) / max(abs(LL_jl)), 1e-3)
})
