test_that("fixed and random site intercepts match Poisson row effects in Julia", {
  skip_on_cran()
  withr::local_seed(20261204)
  fx <- .parity_row_effects_fixture()
  dat <- fx$data
  site_levels <- levels(dat$site)
  trait_levels <- levels(dat$trait)
  fixed_ref <- fx$fixed
  random_ref <- fx$random

  fixed <- gllvmTMB(
    value ~ 0 + trait + site + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson()
  )
  random <- gllvmTMB(
    value ~ 0 + trait + (1 | site) +
      latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson()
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
