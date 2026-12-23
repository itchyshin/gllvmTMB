# Complete Poisson fixture (six traits by 24 sites), simulated in R with seed
# 20261204. The first site is the treatment reference for the fixed model.
# Julia 1.13.4, GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898:
# fit_roweffect_gllvm(Y; family=Poisson(), K=1) supplied fixed values.
# fit_row_random_gllvm(Y; family=Poisson(), K=1) and row_effects(fit, Y)
# supplied random values. Covariances are upper-triangular Lambda Lambda^T,
# excluding the shared site intercept, in R's column-major order.
# See itchyshin/GLLVModels.jl#1649 (jonly_row_effects).

test_that("fixed and random site intercepts match Poisson row effects in Julia", {
  skip_on_cran()
  withr::local_seed(20261204)
  Y <- matrix(c(
    31, 17, 31, 32, 26, 8, 22, 28, 11, 3, 18, 11,
    51, 8, 3, 9, 75, 14, 19, 21, 134, 26, 20, 17,
    11, 51, 22, 28, 53, 83, 17, 30, 89, 66, 32, 24,
    37, 19, 40, 14, 7, 19, 18, 63, 15, 10, 5, 89,
    46, 16, 34, 42, 36, 7, 38, 47, 17, 5, 19, 11,
    63, 13, 7, 23, 113, 13, 23, 26, 164, 34, 24, 18,
    8, 45, 27, 25, 57, 46, 32, 31, 82, 53, 23, 40,
    39, 18, 22, 15, 13, 19, 14, 61, 18, 7, 9, 108,
    25, 22, 31, 32, 35, 17, 19, 34, 23, 8, 15, 10,
    40, 10, 6, 13, 68, 14, 24, 26, 70, 17, 18, 31,
    12, 69, 22, 12, 64, 122, 30, 36, 166, 111, 22, 42,
    42, 16, 72, 21, 9, 13, 14, 107, 11, 5, 5, 198
  ), nrow = 6L, byrow = TRUE)
  site_levels <- sprintf("s%02d", seq_len(ncol(Y)))
  trait_levels <- paste0("t", seq_len(nrow(Y)))
  dat <- data.frame(
    value = as.vector(Y),
    trait = factor(rep(trait_levels, times = ncol(Y)), levels = trait_levels),
    site = factor(rep(site_levels, each = nrow(Y)), levels = site_levels)
  )
  contrasts(dat$site) <- contr.treatment(site_levels)

  fixed <- gllvmTMB(
    value ~ 0 + trait + site + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson()
  )
  random <- gllvmTMB(
    value ~ 0 + trait + (1 | site) +
      latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson()
  )

  fixed_ref <- list(
    ll = -468.0935650016045,
    intercept = c(
      2.544535647943, 2.877310423063, 2.814061732685, 2.907002871012, 2.675131432064,
      3.037381790085
    ),
    site = c(
      0, 0.7078744865891, 0.4500572915265, 0.4286845285032, 0.9804727652376, 0.698324295802,
      0.428920759347, 0.6880804691648, 1.073792350964, 0.4232186124374, 0.2431501619246,
      0.2404433036716, 0.9422608359442, -0.1900423453038, 0.03085843584484,
      -0.0696632151947, 0.3799809981989, -0.100173286088, 0.04632436296615, 1.016897200375,
      0.6829036913625, -0.3402641200771, -0.4925989008973, 1.271465419302
    ),
    covariance = c(
      0.7001029830544, -0.3788110210024, 0.2049666879105, 0.7105672588377, -0.3844730208645,
      0.7211879417072, -0.2757675416568, 0.1492120252918, -0.2798893746983, 0.1086236437669,
      0.4370671938719, -0.2364878795902, 0.4435999351445, -0.172158880208, 0.2728566176445,
      -0.6326109510043, 0.3422924998859, -0.6420664391469, 0.2491827216941,
      -0.3949326025749, 0.5716253537224
    )
  )
  random_ref <- list(
    ll = -518.304565522491,
    intercept = c(
      2.946758162961, 3.276943729883, 3.216125495536, 3.306406514428, 3.077321122159,
      3.434184665324
    ),
    site = c(
      -0.19642644378, 0.1878394901044, 0.1243157155672, 0.134260585971, 0.5265957458096,
      0.04723923520486, 0.06906025985916, 0.3298614616486, 0.4337387519235,
      -0.2553191347313, -0.1557003428071, -0.2559111184815, 0.6043067847388,
      -0.5715403307014, -0.5676571175297, -0.4219037259688, 0.2817357542686,
      -0.4541230709443, -0.2586428842033, 0.4784689066247, 0.595378975305, -0.4938277104044,
      -0.6461447380274, 0.6394505320708
    ),
    covariance = c(
      0.4418194259973, -0.4179190332101, 0.3953115414177, 0.4502505080726, -0.4258940326386,
      0.4588424774716, -0.3367859171399, 0.3185673526513, -0.3432126823343, 0.2567219712618,
      0.2331650937991, -0.2205519378395, 0.237614499885, -0.1777348738863, 0.1230501824215,
      -0.6214545837498, 0.587836757604, -0.6333135792882, 0.4737164996232, -0.3279654713797,
      0.8741258915719
    ),
    sd = 0.42264751308547865
  )

  check_fit <- function(fit, site_effects, ref) {
    ll <- logLik(fit)
    expect_equal(fit$opt$convergence, 0)
    expect_identical(attr(ll, "engine"), "Laplace")
    coefficients <- tidy(fit)
    trait_index <- match(paste0("trait", trait_levels), coefficients$term)
    covariance <- extract_Sigma(fit, level = "unit", part = "shared")$Sigma
    observed <- list(
      ll = as.numeric(ll),
      intercept = coefficients$estimate[trait_index],
      site = site_effects,
      covariance = covariance[upper.tri(covariance, diag = TRUE)]
    )
    if ("sd" %in% names(ref)) {
      observed$sd <- exp(as.numeric(fit$report$log_sigma_re_int))
    }

    # Scorecard #1649, 4 Dec 2026. Use an elementwise bound, including
    # the approved small-magnitude floor for quantities other than logLik.
    for (key in names(ref)) {
      actual <- observed[[key]]
      expected <- ref[[key]]
      expect_length(actual, length(expected))
      magnitude <- pmax(abs(actual), abs(expected))
      tolerance <- if (key == "ll") {
        1e-6 + 1e-6 * magnitude
      } else {
        ifelse(magnitude < 0.05, 1e-4, 1e-6) + 1e-4 * magnitude
      }
      error_ratio <- abs(actual - expected) / tolerance
      expect_true(
        all(is.finite(error_ratio) & error_ratio <= 1),
        info = paste(key, "error / tolerance:", paste(signif(error_ratio, 4), collapse = ", "))
      )
    }
  }

  fixed_coef <- tidy(fixed)
  site_index <- match(paste0("site", site_levels[-1L]), fixed_coef$term)
  check_fit(fixed, c(0, fixed_coef$estimate[site_index]), fixed_ref)
  env <- random$tmb_obj$env
  modes <- env$parList(par = env$last.par.best)$u_re_int
  check_fit(random, modes, random_ref)
})
