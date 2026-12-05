## Parity row jonly_pervar_gaussian (GLLVModels.jl scorecard #1649, MISSING_IN_R).
## GLLVModels.jl fit_gaussian_pervar_gllvm(Y; K) fits Sigma = Lambda Lambda^T +
## diag(psi^2) with per-trait residual variances. gllvmTMB already fits that
## model as latent(0 + trait | site, d = K, unique = TRUE) with gaussian():
## the per-trait Psi plays the role of psi^2. sigma_eps is pinned at a tiny
## fraction of the response SD (about 1e-3 here), which adds about 1e-6 to the
## diagonal. This test pins the existing R syntax to the Julia numbers.
##
## Data: fixtures/gllvmjl-parity/data-gaussian.csv (p = 5, n = 100).
## Reference: fixtures/gllvmjl-parity/gen-pervar-gaussian.jl, GLLVModels.jl main
## dc132ec95, Totoro, 2026-12-04, converged for K = 1 and 2 (default EM route,
## fixed_residual_sd = 0). Observed agreement on the Studio: |logLik diff|
## 3.0e-8 (K = 1) and 1.1e-7 (K = 2). Bands follow
## test-gllvmjl-parity-fixtures.R: 1e-4 on logLik, 1e-3 relative max-abs on
## the total Sigma.

jonly_pervar_ref <- list(
  K1 = list(
    loglik = -584.0823370326061,
    psi2 = c(0.5195240370290803, 0.24119029519953017, 0.2113873720890477,
             0.7479136049692316, 0.4676552486696528),
    LL = c(0.5413432835625089, -0.5691693639880161, 0.6232627481705817,
           0.015513701128587973, -0.4702586109261076, -0.5691693639880161,
           0.5984257581818059, -0.6552996457980639, -0.016311135046046973,
           0.49443080318515525, 0.6232627481705817, -0.6552996457980639,
           0.717578780511998, 0.01786133178945094, -0.5414210965505448,
           0.015513701128587973, -0.016311135046046973, 0.01786133178945094,
           0.00044458836013130476, -0.013476571640534932, -0.4702586109261076,
           0.49443080318515525, -0.5414210965505448, -0.013476571640534932,
           0.40850818300513153)
  ),
  K2 = list(
    loglik = -547.1978690838989,
    psi2 = c(0.18214955719941345, 0.23311687817364046, 0.24662388524365939,
             0.2233207143912699, 0.28476532013603345),
    LL = c(0.8787173463941147, -0.5560628172521711, 0.6732543189312643,
           0.3796453611870851, -0.3487093461591879, -0.5560628172521711,
           0.6064998948938309, -0.6319467089355258, 0.06293947273469652,
           0.5602935323983681, 0.6732543189312643, -0.6319467089355258,
           0.6823428090102288, 0.04569771824237801, -0.5418223009854235,
           0.3796453611870851, 0.06293947273469652, 0.04569771824237801,
           0.5250381963442646, 0.25374999105377594, -0.3487093461591879,
           0.5602935323983681, -0.5418223009854235, 0.25374999105377594,
           0.5913992204237339)
  )
)

for (K in 1:2) {
  local({
    K <- K
    test_that(sprintf("gllvmTMB unique = TRUE matches GLLVModels.jl pervar Gaussian (K = %d)", K), {
      skip_on_cran()
      ref <- jonly_pervar_ref[[sprintf("K%d", K)]]
      d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-gaussian.csv"))
      d$site <- factor(d$site)
      d$trait <- factor(d$trait)
      form <- as.formula(sprintf(
        "y ~ 0 + trait + latent(0 + trait | site, d = %d, unique = TRUE)", K
      ))
      fit <- suppressMessages(suppressWarnings(gllvmTMB(
        form, data = d, trait = "trait", unit = "site", family = gaussian()
      )))
      expect_identical(fit$opt$convergence, 0L)
      expect_lt(abs(as.numeric(logLik(fit)) - ref$loglik), 1e-4)
      Sigma_r <- unname(suppressMessages(
        extract_Sigma(fit, level = "unit", part = "total")
      )$Sigma)
      Sigma_jl <- matrix(ref$LL, 5L, 5L) + diag(ref$psi2)
      expect_identical(dim(Sigma_r), dim(Sigma_jl))
      expect_lt(max(abs(Sigma_r - Sigma_jl)) / max(abs(Sigma_jl)), 1e-3)
    })
  })
}
