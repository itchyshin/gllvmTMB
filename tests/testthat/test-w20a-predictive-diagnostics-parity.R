# This stub cannot simulate. Invalid arguments must fail before model work.
w20a_fit <- function() {
  structure(list(
    tmb_data = list(
      y = c(1, 2), trait_id = 0:1, family_id_vec = c(2L, 2L),
      link_id_vec = c(0L, 0L)
    ),
    data = data.frame(trait = c("a", "b")), trait_col = "trait"
  ), class = "gllvmTMB_multi")
}

w20a_error <- function(expr, arg, guidance) {
  err <- tryCatch(expr, error = identity)
  expect_s3_class(err, "rlang_error")
  msg <- gsub("[[:space:]]+", " ", conditionMessage(err))
  expect_match(msg, arg, fixed = TRUE)
  expect_match(msg, guidance, fixed = TRUE)
}

test_that("both diagnostics check the fit before reading model fields", {
  skip_if_not_installed("ggplot2")
  for (fun in list(predictive_check, gllvmTMB:::residuals.gllvmTMB_multi)) {
    for (obj in list(NULL, list(), structure(1, class = "gllvmTMB_multi"))) {
      w20a_error(fun(obj), "gllvmTMB_multi", "Fit the model")
    }
    fit <- w20a_fit()
    fit$tmb_data["trait_id"] <- list(NULL)
    w20a_error(fun(fit), "trait_id", "Refit")
    fit$tmb_data <- 1
    w20a_error(fun(fit), "trait_id", "Refit")
  }
})

test_that("both draw counts are checked before coercion, even for exact residuals", {
  skip_if_not_installed("ggplot2")
  fit <- w20a_fit()
  for (fun in list(predictive_check, stats::residuals)) {
    for (x in list(-1, 0, 1, 2.5, NA, NaN, Inf, -Inf, TRUE, "3", 2^31,
                   numeric(), 2:3, matrix(3))) {
      w20a_error(fun(fit, nsim = x), "nsim", "whole number")
      w20a_error(fun(fit, ndraws = x), "ndraws", "whole number")
    }
    w20a_error(fun(fit, nsim = 2, ndraws = 2.5), "ndraws", "whole number")
    w20a_error(fun(fit, nsim = 2, ndraws = 3), "nsim", "Drop one")
  }
  expect_identical(gllvmTMB:::.gllvmTMB_resolve_nsim(), 50L)
  expect_identical(gllvmTMB:::.gllvmTMB_resolve_nsim(2, 2L), 2L)
})

test_that("seed, conditioning and trait errors precede simulation and RNG use", {
  skip_if_not_installed("ggplot2")
  fit <- w20a_fit()
  set.seed(12)
  before <- .Random.seed
  for (fun in list(predictive_check, stats::residuals)) {
    for (x in list(TRUE, "1", 1.2, NA, NaN, Inf, 2^31, -2^31, 1:2, numeric())) {
      w20a_error(fun(fit, seed = x), "seed", "reproducible")
    }
    for (x in list(NA, NULL, 1, "TRUE", c(TRUE, FALSE), matrix(TRUE))) {
      w20a_error(fun(fit, condition_on_RE = x), "condition_on_RE", "Use TRUE")
    }
    for (x in list(1, FALSE, character(), "", " ", NA_character_, c("a", NA),
                   c("a", "typo"), "unknown")) {
      w20a_error(fun(fit, trait = x), "trait", "Pass")
    }
  }
  w20a_error(residuals(fit, "simulation_rank", trait = "typo"), "trait", "Pass")
  w20a_error(predictive_check(fit, "dens_overlay", seed = Inf), "seed", "Use")
  expect_identical(.Random.seed, before)
})

test_that("unsupported choices and malformed grouped checks name valid options", {
  skip_if_not_installed("ggplot2")
  fit <- w20a_fit()
  for (x in list(NULL, NA_character_, "", 1, character(), c("x", "y"), "bad")) {
    w20a_error(predictive_check(fit, type = x), "type", "rq_qq")
    w20a_error(predictive_check(fit, stat = x), "stat", "zero_fraction")
    w20a_error(predictive_check(fit, residual_type = x), "residual_type", "simulation_rank")
    w20a_error(residuals(fit, type = x), "type", "simulation_rank")
    w20a_error(residuals(fit, scale = x), "scale", "uniform")
  }
  w20a_error(predictive_check(fit, stat = "m"), "stat", "median")
  for (x in list(NA, 1, character(), c("trait", "family"), "missing")) {
    w20a_error(predictive_check(fit, "stat_grouped", group = x), "group", "group by trait")
  }
})

test_that("rootogram limits are checked before drawing", {
  skip_if_not_installed("ggplot2")
  for (x in list(-1, 1.5, TRUE, "2", Inf, NaN, NA, 2^31, 1:2, numeric(), matrix(2))) {
    w20a_error(predictive_check(w20a_fit(), "rootogram", max_count = x),
                "max_count", "whole number")
  }
  expect_silent(gllvmTMB:::.gllvmTMB_validate_max_count(0))
  draws <- list(row_data = data.frame(family_id = 0L), observed = 1)
  w20a_error(gllvmTMB:::.gllvmTMB_plot_rootogram(draws), "requires Poisson", "rq_qq")
})

test_that("abbreviations, equal aliases and integer boundary seeds preserve results", {
  skip_if_not_installed("ggplot2")
  set.seed(1226)
  dat <- expand.grid(trait = c("a", "b"), id = factor(1:30))
  dat$value <- rpois(nrow(dat), 3)
  fit <- gllvmTMB(value ~ 0 + trait, data = dat, unit = "id", family = poisson())
  a <- residuals(fit, "sim", scale = "uni", nsim = 2, ndraws = 2L,
                 trait = "a", seed = .Machine$integer.max)
  b <- residuals(fit, "simulation_rank", scale = "uniform", ndraws = 2L,
                 trait = "a", seed = .Machine$integer.max)
  expect_identical(a, b)
  expect_equal(nrow(a), 30L)
  expect_true(all(a$trait == "a"))
  expect_equal(unique(a$nsim), 2L)
  expect_identical(residuals(fit, seed = -1), residuals(fit, "rand", seed = -1))
  p <- predictive_check(fit, "root", max_count = 0, seed = 0, nsim = 2)
  expect_s3_class(p, "ggplot")
  expect_identical(attr(p, "gllvmTMB_diagnostic")$nsim, 2L)
})

test_that("a factor trait filters like its character names", {
  meta <- data.frame(trait = factor(c("a", "b", "a")))
  keep <- gllvmTMB:::.gllvmTMB_trait_keep
  expect_identical(keep(meta, meta$trait[1]), c(TRUE, FALSE, TRUE))
  expect_identical(keep(meta, unique(meta$trait)), c(TRUE, TRUE, TRUE))
  expect_identical(keep(meta, factor("b", levels = c("z", "b"))), c(FALSE, TRUE, FALSE))
  expect_error(keep(meta, factor("typo")), "typo")
  expect_error(keep(meta, factor(NA_character_)), "non-empty trait names")
})
