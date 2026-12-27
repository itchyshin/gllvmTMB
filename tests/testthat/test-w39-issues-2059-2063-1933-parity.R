# GLLVModels.jl dc132ec95, scorecard #1649. Compare point estimates on
# the original fixtures. The two engines need not choose the same factor sign.
.expect_scorecard_match <- function(actual, expected) {
  expect_length(actual, length(expected))
  scale <- pmax(abs(actual), abs(expected))
  tolerance <- ifelse(scale < 0.05, 1e-4, 1e-6) + 1e-4 * scale
  expect_lte(max(abs(actual - expected) / tolerance), 1)
}

test_that("#2059 fixed and random Poisson effects shift all traits at a site together", {
  withr::local_seed(20261204)
  fx <- .parity_row_effects_fixture()
  dat <- fx$data
  fixed <- gllvmTMB(
    value ~ 0 + trait + site + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson()
  )
  random <- gllvmTMB(
    value ~ 0 + trait + (1 | site) + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson()
  )

  # fit_roweffect_gllvm: rho[1] is fixed at zero under treatment coding.
  traits <- paste0("trait", levels(dat$trait))
  sites <- paste0("site", levels(dat$site)[-1L])
  expect_identical(names(coef(fixed)), c(traits, sites))
  expect_null(fixed$re_int)
  fixed_site <- c(0, coef(fixed)[sites])

  # fit_row_random_gllvm: row_effects(fit, Y) gives fitted modes, not SDs.
  expect_identical(names(coef(random)), traits)
  expect_identical(random$re_int$groups, "site")
  expect_equal(random$re_int$n_groups, 24L)
  env <- random$tmb_obj$env
  random_site <- env$parList(par = env$last.par.best)$u_re_int
  .expect_scorecard_match(exp(random$report$log_sigma_re_int), fx$random$sd)

  check_site <- function(fit, site, ref) {
    expect_equal(fit$opt$convergence, 0L)
    ll <- logLik(fit)
    expect_identical(attr(ll, "engine"), "Laplace")
    expect_true(is.finite(as.numeric(ll)))
    expect_lt(abs(as.numeric(ll) - ref$ll), 1e-4)
    .expect_scorecard_match(site, ref$site)
    beta <- coef(fit)[traits]
    .expect_scorecard_match(beta, ref$intercept)
    tab <- tidy(fit)
    expect_equal(tab$estimate[match(names(coef(fit)), tab$term)], unname(coef(fit)))
    sigma <- extract_Sigma(fit, level = "unit", part = "shared")$Sigma
    .expect_scorecard_match(sigma[upper.tri(sigma, diag = TRUE)], ref$covariance)

    # Reconstruct all 144 predictors independently of TMB's group indexing.
    env <- fit$tmb_obj$env
    z <- env$parList(par = env$last.par.best)$z_B
    eta <- beta[dat$trait] + site[dat$site] +
      fit$report$Lambda_B[dat$trait, 1L] * z[1L, dat$site]
    expect_equal(fit$report$eta, unname(eta), tolerance = 1e-8)
  }
  check_site(fixed, fixed_site, fx$fixed)
  check_site(random, random_site, fx$random)
})

test_that("#2063 independent Bernoulli and positive Poisson fits give Julia's hurdle logLik", {
  fixture <- test_path("fixtures", "gllvmjl-parity")
  counts <- read.csv(file.path(fixture, "data-hurdle-poisson.csv"))
  ref <- read.csv(file.path(fixture, "reference-hurdle-poisson.csv"))
  dat <- data.frame(
    site = factor(rep(seq_len(nrow(counts)), each = ncol(counts))),
    trait = factor(rep(names(counts), nrow(counts)), levels = names(counts)),
    y = as.vector(t(as.matrix(counts)))
  )
  dat$present <- as.integer(dat$y > 0)
  # Zero-only sites contribute to the presence likelihood only.
  pos <- droplevels(dat[dat$present == 1L, ])
  expect_equal(nlevels(dat$site), 96L)
  expect_equal(nlevels(pos$site), 92L)
  presence <- gllvmTMB(
    present ~ 0 + trait, data = dat, trait = "trait", unit = "site",
    family = binomial()
  )
  positive <- gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = pos, trait = "trait", unit = "site", family = truncated_poisson(),
    control = gllvmTMBcontrol(laplace_auto_refit = FALSE)
  )
  for (fit in list(presence, positive)) {
    expect_equal(fit$opt$convergence, 0L)
    expect_true(is.finite(as.numeric(logLik(fit))))
  }
  ll_presence <- as.numeric(logLik(presence))
  ll_positive <- as.numeric(logLik(positive))
  joint <- ref$value[ref$quantity == "loglik"]
  expect_length(joint, 1L)
  expect_lt(abs(ll_presence + ll_positive - joint), 1e-4)

  # An independent Bernoulli MLE checks both the logit direction and the
  # likelihood contribution of all 384 cells, including the four empty sites.
  prob <- colMeans(counts > 0)
  terms <- paste0("trait", names(counts))
  expect_equal(unname(coef(presence)[terms]), unname(qlogis(prob)), tolerance = 1e-5)
  bernoulli <- sum(dbinom(dat$present, 1L, prob[dat$trait], log = TRUE))
  expect_lt(abs(ll_presence - bernoulli), 1e-6)
  expect_lt(abs(ll_positive - (joint - bernoulli)), 1e-4)

  check_intercepts <- function(fit, quantity) {
    rows <- ref[ref$quantity == quantity, ]
    expect_setequal(rows$i, seq_along(terms))
    .expect_scorecard_match(coef(fit)[terms[rows$i]], rows$value)
  }
  check_intercepts(presence, "occurrence")
  check_intercepts(positive, "count")
  sigma <- extract_Sigma(positive, level = "unit", part = "shared")$Sigma
  rows <- ref[ref$quantity == "LL", ]
  .expect_scorecard_match(sigma[cbind(rows$i, rows$j)], rows$value)
  # Hurdle NB remains KNOWN_GAP: shared vs per-trait size and expected vs
  # observed Laplace curvature. See test-parity-jonly-hurdle-nb-known-gap.R.
})

test_that("#1933 converged replicated AR1 fit has spatial range below sampling resolution", {
  fx <- .temporal_spatial_rep_fixture()
  fit <- .temporal_spatial_rep_fit(fx)
  expect_identical(fit$temporal$workflow, "replicated")
  expect_true(isTRUE(fit$use$spatial_indep))
  expect_equal(fit$opt$convergence, 0L)
  fixed <- fit$opt$par
  expect_true(all(is.finite(fixed)))
  ll <- as.numeric(logLik(fit))
  expect_true(is.finite(ll))
  expect_lt(abs(-ll - .temporal_spatial_rep_dense_nll(fit, fixed)), 2e-6)
  diagnostics <- check_gllvmTMB(fit)
  rows <- match(c("optimizer_convergence", "max_gradient"), diagnostics$component)
  expect_identical(diagnostics$status[rows], c("PASS", "PASS"))
  expect_lt(max(abs(fit$tmb_obj$gr(fixed))), 0.01)

  # The deterministic offsets identify trait contrasts, but there is no
  # generating AR1 correlation or spatial range to recover.
  expect_equal(unname(diff(coef(fit))), c(1, 1), tolerance = 1e-5)
  time <- extract_temporal(fit)$time
  phi <- time$value[time$parameter == "phi"]
  expect_equal(phi, (1 - 1e-6) * tanh(fixed[["theta_temporal_time"]]))
  expect_gt(phi, 0.8)
  expect_lt(phi, 1)
  kappa <- fit$report$kappa
  expect_equal(kappa, exp(fixed[["log_kappa_spde"]]))
  expect_true(is.finite(kappa) && kappa > 0)
  spacing <- min(dist(unique(fx$data[c("lon", "lat")])))
  expect_lt(sqrt(8) / kappa, spacing)
})
