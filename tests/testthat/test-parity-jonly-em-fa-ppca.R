## Parity row jonly_em_fa_ppca (GLLVModels.jl scorecard #1649, MISSING_IN_R).
## GLLVModels.jl em_fa(Yc, K) matches a Gaussian latent term with d = K
## and unique = TRUE (trait-specific unique variances). ppca_init(Yc, K)
## matches unique = FALSE (one common Gaussian residual variance).
## Julia centers each trait for the zero-mean fits; the R ML intercepts
## equal the trait means, so the log likelihoods are comparable.
## For EM FA, R keeps a small fixed Gaussian residual floor that Julia's
## centred FA model does not have, so that comparison is fixture-level
## agreement, not identical parameter spaces. These tests compare fitted
## results, not the R optimizer's starting values.
##
## Data: fixtures/gllvmjl-parity/data-gaussian.csv (100 sites, five traits).
## Reference: fixtures/gllvmjl-parity/gen-em-fa-ppca.jl, GLLVModels.jl main
## dc132ec95, Totoro, 2026-12-04 ~21:45 MT (Julia 1.12.6).
## All four R fits converged (R 4.5.3, gllvmTMB c6a2bced7); both EM fits
## converged in Julia, and PPCA is closed form.
## Observed agreement: logLik differences <= 7e-9 and covariance diagonals
## within ~1e-5.
## Bands: 1e-4 absolute on logLik, 1e-3 relative max-abs on Lambda Lambda^T,
## on the trait-specific unique variances (EM FA) and on the common residual
## SD (PPCA; Julia sigma_eps 0.681162285139754 for K = 1 and
## 0.4868460988060099 for K = 2, R report$sigma_eps agrees to ~1e-6 relative).

## Shared covariances are stored column-major, as printed by the generator.
jonly_em_fa_ppca_ref <- list(
  "EM FA (K = 1)" = list(
    formula = y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = TRUE),
    loglik = -584.0823369994375,
    LLt = matrix(c(
      0.5413519472584949, -0.5691686583463625, 0.6232747177970911,
      0.015518078975058866, -0.47025843092164377,
      -0.5691686583463625, 0.5984146972858515, -0.6553009307647067,
      -0.01631545658065157, 0.49442208817978456,
      0.6232747177970911, -0.6553009307647067, 0.7175948582291678,
      0.017866429303364836, -0.5414226222122287,
      0.015518078975058866, -0.01631545658065157, 0.017866429303364836,
      0.00044483219520253647, -0.013480153727506187,
      -0.47025843092164377, 0.49442208817978456, -0.5414226222122287,
      -0.013480153727506187, 0.4085013325855664
    ), nrow = 5, ncol = 5),
    psi = c(0.5195165390614781, 0.24120264475150846, 0.21137283960430722,
            0.747913362091465, 0.46766297877461993)
  ),
  "PPCA (K = 1)" = list(
    formula = y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    loglik = -603.6254168070492,
    LLt = matrix(c(
      0.5880756155598406, -0.5564600884312427, 0.604066263815381,
      0.05011381078569701, -0.4817719611617846,
      -0.5564600884312427, 0.5265442433319152, -0.5715910636101404,
      -0.047419642718714135, 0.4558714237055461,
      0.604066263815381, -0.5715910636101404, 0.620491721515263,
      0.051476479632722595, -0.4948720553783864,
      0.05011381078569701, -0.047419642718714135, 0.051476479632722595,
      0.004270529103768104, -0.04105497365424956,
      -0.4817719611617846, 0.4558714237055461, -0.4948720553783864,
      -0.04105497365424956, 0.39468431681308846
    ), nrow = 5, ncol = 5),
    sigma_eps = 0.681162285139754
  ),
  "EM FA (K = 2)" = list(
    formula = y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = TRUE),
    loglik = -547.1978689669912,
    LLt = matrix(c(
      0.8787626259117396, -0.5560633002336177, 0.6732620945322333,
      0.37964527082054267, -0.34870759929992357,
      -0.5560633002336177, 0.606498640212829, -0.6319404232056945,
      0.06294111970690988, 0.5603015050746218,
      0.6732620945322333, -0.6319404232056945, 0.682334290029261,
      0.045697882989631615, -0.5418229586213225,
      0.37964527082054267, 0.06294111970690988, 0.045697882989631615,
      0.5249814106800463, 0.2537427177859546,
      -0.34870759929992357, 0.5603015050746218, -0.5418229586213225,
      0.2537427177859546, 0.5914158036187314
    ), nrow = 5, ncol = 5),
    psi = c(0.18210619816531945, 0.23311895793587809, 0.2466337467824286,
            0.22337671300171594, 0.2847486213928035)
  ),
  "PPCA (K = 2)" = list(
    formula = y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
    loglik = -548.0297205740436,
    LLt = matrix(c(
      0.8395688523814759, -0.5508526753732393, 0.6673605986839134,
      0.3663822316034418, -0.34604642218338366,
      -0.5508526753732393, 0.6047584031692417, -0.6327066809244271,
      0.05415356512231312, 0.5684613658790361,
      0.6673605986839134, -0.6327066809244271, 0.6864872328125262,
      0.05538858160530711, -0.5484423855008018,
      0.3663822316034418, 0.05415356512231312, 0.05538858160530711,
      0.5164096123604173, 0.2622477383852531,
      -0.34604642218338366, 0.5684613658790361, -0.5484423855008018,
      0.2622477383852531, 0.621656999471116
    ), nrow = 5, ncol = 5),
    sigma_eps = 0.4868460988060099
  )
)

## The two PPCA cases repeat gaussian_K1 and gaussian_K2 in
## test-gllvmjl-parity-fixtures.R; the two EM FA cases are only checked here.
for (case in names(jonly_em_fa_ppca_ref)) {
  test_that(paste("gllvmTMB Gaussian fit matches GLLVModels.jl", case), {
    skip_on_cran()
    ref <- jonly_em_fa_ppca_ref[[case]]
    d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-gaussian.csv"))
    d$site <- factor(d$site)
    d$trait <- factor(d$trait)
    expect_identical(levels(d$trait), paste0("t", 1:5))

    fit <- suppressMessages(gllvmTMB(
      ref$formula, data = d, trait = "trait", unit = "site", family = gaussian()
    ))
    expect_equal(fit$opt$convergence, 0)
    ll_r <- as.numeric(logLik(fit))
    expect_true(is.finite(ll_r))
    expect_lt(abs(ll_r - ref$loglik), 1e-4)

    ## Lambda Lambda^T is invariant to latent-axis rotations and signs.
    LL_r <- unname(suppressMessages(
      extract_Sigma(fit, level = "unit", part = "shared")
    )$Sigma)
    expect_identical(dim(LL_r), dim(ref$LLt))
    expect_true(all(is.finite(LL_r)))
    expect_lt(max(abs(LL_r - ref$LLt)) / max(abs(ref$LLt)), 1e-3)

    ## For PPCA the common residual variance is not in extract_Sigma().
    if (!is.null(ref$psi)) {
      total <- unname(suppressMessages(
        extract_Sigma(fit, level = "unit", part = "total")
      )$Sigma)
      expect_identical(dim(total), dim(LL_r))
      expect_true(all(is.finite(total)))
      psi_r <- diag(total) - diag(LL_r)
      expect_true(all(is.finite(psi_r)))
      expect_lt(max(abs(psi_r - ref$psi)) / max(abs(ref$psi)), 1e-3)
    }

    ## PPCA: the common Gaussian residual SD (Julia ppca_init sigma).
    if (!is.null(ref$sigma_eps)) {
      sigma_r <- as.numeric(fit$report$sigma_eps)
      expect_gte(length(sigma_r), 1L)
      expect_true(all(is.finite(sigma_r)))
      expect_lt(max(abs(sigma_r - ref$sigma_eps)) / ref$sigma_eps, 1e-3)
    }
  })
}
