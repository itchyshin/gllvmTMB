## #1982: single-trial binomial fits map every `s_B` row off (`diag_B_skip`),
## so `predict(newdata)` must not reshape an empty `s_B` slice into an all-NA
## matrix. Training-row `report$eta` and in-sample `predict()` stay finite.

.skip_predict_binomial_spatial_1982 <- function() {
  testthat::skip_on_cran()
  testthat::skip_if_not_installed("TMB")
  testthat::skip_if_not_installed("fmesher")
}

.binomial_single_trial_spatial_fit_1982 <- function() {
  set.seed(1127)
  sim <- simulate_site_trait(
    n_sites = 24, n_species = 1, n_traits = 2,
    mean_species_per_site = 1, n_predictors = 0,
    alpha = rep(0, 2), beta = matrix(0, 2, 0),
    sigma2_eps = 0.1, spatial_range = 0.25, sigma2_spa = rep(0.3, 2),
    seed = 1127
  )
  df <- sim$data
  df$value <- stats::rbinom(nrow(df), 1, stats::plogis(df$value))
  mesh <- make_mesh(df, c("lon", "lat"), cutoff = 0.08, extend = 0.15)
  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait +
      spatial_latent(0 + trait | coords, d = 1) +
      latent(0 + trait | site, d = 1),
    data = df, mesh = mesh, unit = "site", family = binomial(),
    silent = TRUE, control = gllvmTMBcontrol(se = FALSE, n_init = 2L)
  ))
  list(fit = fit, df = df)
}

test_that("#1982 spatial single-trial binomial: predict(newdata=training) matches in-sample link scale", {
  .skip_predict_binomial_spatial_1982()
  fx <- .binomial_single_trial_spatial_fit_1982()
  fit <- fx$fit
  df <- fx$df
  testthat::expect_true(isTRUE(fit$fit_health$converged))
  testthat::expect_true(isTRUE(all(fit$tmb_data$diag_B_skip == 1L)))

  pr_in <- predict(fit, type = "link")
  pr_new <- suppressMessages(predict(fit, newdata = df, type = "link"))
  testthat::expect_equal(sum(is.na(pr_in$est)), 0L)
  testthat::expect_equal(sum(is.na(pr_new$est)), 0L)
  testthat::expect_equal(pr_new$est, pr_in$est, tolerance = 1e-8)
  testthat::expect_equal(
    max(abs(as.numeric(pr_new$est) - fit$report$eta)),
    0,
    tolerance = 1e-8
  )
})

test_that("#1982 non-spatial single-trial binomial: predict(newdata=training) matches in-sample", {
  testthat::skip_on_cran()
  set.seed(2711)
  sim <- simulate_site_trait(
    n_sites = 20, n_species = 1, n_traits = 2,
    mean_species_per_site = 1, n_predictors = 0,
    seed = 2711
  )
  df <- sim$data
  df$value <- stats::rbinom(nrow(df), 1, stats::plogis(df$value))
  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = df, unit = "site", family = binomial(),
    silent = TRUE, control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  ))
  testthat::expect_true(isTRUE(all(fit$tmb_data$diag_B_skip == 1L)))
  pr_in <- predict(fit, type = "link")$est
  pr_new <- suppressMessages(predict(fit, newdata = df, type = "link"))$est
  testthat::expect_false(anyNA(pr_new))
  testthat::expect_equal(pr_new, pr_in, tolerance = 1e-8)
})

test_that("#1982 partly mapped s_B: predict(newdata) reads the fitted modes", {
  testthat::skip_on_cran()
  set.seed(2711)
  df <- expand.grid(site = factor(1:40), trait = factor(c("g", "b")))
  u <- stats::rnorm(40)
  is_b <- df$trait == "b"
  df$value <- u[as.integer(df$site)] + stats::rnorm(nrow(df), 0, 0.6)
  df$value[is_b] <- stats::rbinom(sum(is_b), 1, stats::plogis(df$value[is_b]))
  df$fam <- factor(ifelse(is_b, "b", "g"), levels = c("g", "b"))
  families <- list(g = stats::gaussian(), b = stats::binomial())
  attr(families, "family_var") <- "fam"
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = df, unit = "site", family = families,
    silent = TRUE, control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
  ## Only the single-trial binomial trait has its diagonal row mapped off.
  testthat::expect_equal(sort(as.integer(fit$tmb_data$diag_B_skip)), c(0L, 1L))
  env <- fit$tmb_obj$env
  testthat::expect_equal(sum(names(env$last.par.best) == "s_B"), 40L)

  ## `last.par` is wherever TMB last evaluated; predictions must not use it.
  env$last.par <- env$last.par.best + 0.5
  pr_in <- predict(fit, type = "link")$est
  testthat::expect_no_warning(
    pr_new <- suppressMessages(predict(fit, newdata = df, type = "link"))$est
  )
  testthat::expect_equal(pr_new, pr_in, tolerance = 1e-8)
})

## Mixed-family fits where only some traits have their diagonal row mapped off.
.mixed_families_1982 <- function() {
  families <- list(
    gau = stats::gaussian(), bin = stats::binomial(), poi = stats::poisson()
  )
  attr(families, "family_var") <- "fam"
  families
}

.expect_newdata_matches_1982 <- function(fit, df) {
  rows <- rev(seq_len(nrow(df)))[seq_len(37L)]
  for (type in c("link", "response")) {
    pr_in <- predict(fit, type = type)$est
    testthat::expect_no_warning(
      pr_new <- suppressMessages(predict(fit, newdata = df, type = type))$est
    )
    testthat::expect_equal(pr_new, pr_in, tolerance = 1e-8)
    pr_sub <- suppressMessages(
      predict(fit, newdata = df[rows, ], type = type)
    )$est
    testthat::expect_equal(pr_sub, pr_in[rows], tolerance = 1e-8)
  }
  ## The conditional draws use the same predictor, so one seed gives one answer.
  sim_in <- simulate(fit, nsim = 2L, seed = 1982L, condition_on_RE = TRUE)
  sim_new <- suppressMessages(
    simulate(fit, nsim = 2L, seed = 1982L, newdata = df)
  )
  testthat::expect_equal(unname(sim_new), unname(sim_in), tolerance = 1e-8)
}

test_that("#1982 two of four traits mapped: newdata matches in-sample for every trait", {
  testthat::skip_on_cran()
  ## Two free rows of four: the short vector divides the full length, so the
  ## old recycling gave wrong values with no base-R warning.
  set.seed(101)
  n <- 50L
  df <- expand.grid(
    trait = factor(c("g", "b", "p", "b2"), levels = c("g", "b", "p", "b2")),
    unit = factor(seq_len(n))
  )
  eta <- 0.7 * stats::rnorm(n)[as.integer(df$unit)] +
    stats::rnorm(nrow(df), 0, 0.5)
  is_b <- df$trait %in% c("b", "b2")
  is_p <- df$trait == "p"
  df$value <- eta + stats::rnorm(nrow(df), 0, 0.3)
  df$value[is_b] <- stats::rbinom(sum(is_b), 1, stats::plogis(eta[is_b]))
  df$value[is_p] <- stats::rpois(sum(is_p), exp(1 + eta[is_p]))
  df$fam <- factor(
    ifelse(is_b, "bin", ifelse(is_p, "poi", "gau")),
    levels = c("gau", "bin", "poi")
  )
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df, trait = "trait", unit = "unit",
    family = .mixed_families_1982(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  )))
  testthat::expect_equal(as.integer(fit$tmb_data$diag_B_skip), c(0L, 1L, 0L, 1L))
  testthat::expect_equal(
    sum(names(fit$tmb_obj$env$last.par.best) == "s_B"), 2L * n
  )
  .expect_newdata_matches_1982(fit, df)
})

test_that("#1982 within-unit tier with one mapped trait: newdata matches in-sample", {
  testthat::skip_on_cran()
  set.seed(202)
  df <- expand.grid(
    rep = 1:3, trait = factor(c("g", "b", "p"), levels = c("g", "b", "p")),
    unit = factor(1:40)
  )
  df$obs <- factor(paste(df$unit, df$rep))
  eta <- 0.7 * stats::rnorm(40)[as.integer(df$unit)] +
    0.5 * stats::rnorm(120)[as.integer(df$obs)]
  is_b <- df$trait == "b"
  is_p <- df$trait == "p"
  df$value <- eta + stats::rnorm(nrow(df), 0, 0.3)
  df$value[is_b] <- stats::rbinom(sum(is_b), 1, stats::plogis(eta[is_b]))
  df$value[is_p] <- stats::rpois(sum(is_p), exp(1 + eta[is_p]))
  df$fam <- factor(
    ifelse(is_b, "bin", ifelse(is_p, "poi", "gau")),
    levels = c("gau", "bin", "poi")
  )
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1) +
      unique(0 + trait | obs),
    data = df, trait = "trait", unit = "unit", unit_obs = "obs",
    family = .mixed_families_1982(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  )))
  testthat::expect_true(isTRUE(fit$use$diag_W))
  testthat::expect_equal(as.integer(fit$tmb_data$diag_W_skip), c(0L, 1L, 0L))
  testthat::expect_equal(
    sum(names(fit$tmb_obj$env$last.par.best) == "s_W"), 2L * 120L
  )
  .expect_newdata_matches_1982(fit, df)
})

test_that("#1982 unreadable random effects stop instead of becoming zeros", {
  fake <- function(par_list) {
    list(tmb_obj = list(env = list(parList = function(par) par_list)))
  }
  read <- function(par_list, n_row = 2L, n_col = 3L) {
    gllvmTMB:::.gllvmTMB_predict_random_effect_matrix(
      fake(par_list), c(s_B = 1), "s_B", n_row, n_col
    )
  }
  full <- matrix(as.numeric(1:6), 2L, 3L)
  testthat::expect_identical(read(list(s_B = full)), full)
  testthat::expect_identical(read(list(s_B = full), 2, 3), full)
  testthat::expect_error(
    read(list(s_B = matrix(0, 2L, 2L))),
    "the fit has 2 x 2", fixed = TRUE,
    class = "gllvmTMB_predict_random_effect_mismatch"
  )
  testthat::expect_error(
    read(list(b_fix = 0)),
    "the fit has no such block", fixed = TRUE,
    class = "gllvmTMB_predict_random_effect_mismatch"
  )
})
