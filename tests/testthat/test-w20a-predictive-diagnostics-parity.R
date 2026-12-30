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

sim_rank <- function(fit, ...) residuals(fit, "simulation_rank", ...)

test_that("draw counts are checked before coercion on the paths that read them", {
  skip_if_not_installed("ggplot2")
  fit <- w20a_fit()
  for (fun in list(predictive_check, sim_rank)) {
    for (x in list(-1, 0, 1, 2.5, NA, NaN, Inf, -Inf, TRUE, 2^31, numeric(), 2:3)) {
      w20a_error(fun(fit, nsim = x), "nsim", "whole number")
      w20a_error(fun(fit, ndraws = x), "ndraws", "whole number")
    }
    w20a_error(fun(fit, nsim = 2, ndraws = 2.5), "ndraws", "Drop one")
    w20a_error(fun(fit, nsim = 2, ndraws = 3), "nsim", "Drop one")
  }
  expect_identical(gllvmTMB:::.gllvmTMB_resolve_nsim(), 50L)
  expect_identical(gllvmTMB:::.gllvmTMB_resolve_nsim(2, 2L), 2L)
  expect_identical(gllvmTMB:::.gllvmTMB_resolve_nsim("3"), 3L)
  expect_identical(gllvmTMB:::.gllvmTMB_resolve_nsim(matrix(3), "3"), 3L)
})

test_that("seed, conditioning and trait errors precede simulation and RNG use", {
  skip_if_not_installed("ggplot2")
  fit <- w20a_fit()
  set.seed(12)
  before <- .Random.seed
  for (fun in list(predictive_check, stats::residuals, sim_rank)) {
    for (x in list(NA, NaN, Inf, 2^31, -2^31, "a")) {
      w20a_error(fun(fit, seed = x), "seed", "reproducible")
    }
    for (x in list(1, FALSE, character(), "", " ", NA_character_, c("a", NA),
                   c("a", "typo"), "unknown")) {
      w20a_error(fun(fit, trait = x), "trait", "Pass")
    }
  }
  w20a_error(residuals(fit, seed = numeric()), "seed", "reproducible")
  for (x in list("1", factor(1), numeric())) {
    w20a_error(sim_rank(fit, seed = x), "seed", "reproducible")
  }
  ## simulate() reads `condition_on_RE` with isTRUE(): refuse values that ask
  ## for TRUE but would be run as FALSE.
  for (x in list(1, "TRUE", "yes", c(TRUE, FALSE), matrix(1))) {
    w20a_error(sim_rank(fit, condition_on_RE = x), "condition_on_RE", "Use TRUE")
    w20a_error(predictive_check(fit, "dens_overlay", condition_on_RE = x),
               "condition_on_RE", "Use TRUE")
  }
  w20a_error(predictive_check(fit, "dens_overlay", seed = Inf), "seed", "Use")
  expect_identical(.Random.seed, before)
})

test_that("unsupported choices and malformed grouped checks name valid options", {
  skip_if_not_installed("ggplot2")
  fit <- w20a_fit()
  for (x in list(NA_character_, "", 1, character(), c("x", "y"), "bad")) {
    w20a_error(predictive_check(fit, type = x), "type", "rq_qq")
    w20a_error(predictive_check(fit, stat = x), "stat", "zero_fraction")
    w20a_error(predictive_check(fit, residual_type = x), "residual_type", "simulation_rank")
    w20a_error(residuals(fit, type = x), "type", "simulation_rank")
    w20a_error(residuals(fit, scale = x), "scale", "uniform")
  }
  w20a_error(predictive_check(fit, stat = "m"), "stat", "median")
  ## factor("trait") would index the metadata by its integer code.
  for (x in list(NA, 1, character(), c("trait", "family"), "missing",
                 factor("trait"), matrix("trait"))) {
    w20a_error(predictive_check(fit, "stat_grouped", group = x), "group", "group by trait")
  }
})

test_that("rootogram limits are checked before drawing", {
  skip_if_not_installed("ggplot2")
  for (x in list(-1, 1.5, "2", Inf, NaN, NA, 2^31, 1:2, numeric())) {
    w20a_error(predictive_check(w20a_fit(), "rootogram", max_count = x),
                "max_count", "whole number")
  }
  expect_silent(gllvmTMB:::.gllvmTMB_validate_max_count(0))
  draws <- list(row_data = data.frame(family_id = 0L), observed = 1)
  w20a_error(gllvmTMB:::.gllvmTMB_plot_rootogram(draws), "requires Poisson", "rq_qq")
})

test_that("NULL choices, ignored arguments and coercible values still work", {
  skip_if_not_installed("ggplot2")
  set.seed(1230)
  dat <- expand.grid(trait = c("1", "2"), id = factor(1:30))
  dat$value <- rpois(nrow(dat), 3)
  fit <- gllvmTMB(value ~ 0 + trait, data = dat, unit = "id", family = poisson())
  res <- function(...) {
    out <- residuals(fit, ...)
    attr(out, "gllvmTMB_diagnostic") <- NULL
    out
  }
  base <- res(seed = 1)

  ## NULL choices take the first option.
  expect_identical(res(type = NULL, scale = NULL, seed = 1), base)
  expect_identical(res(type = matrix("randomized_quantile"), seed = 1), base)
  ## Exact residuals do not read the draw counts or `condition_on_RE`.
  expect_identical(res(nsim = 1, seed = 1), base)
  expect_identical(res(ndraws = 0, seed = 1), base)
  expect_identical(res(nsim = 2, ndraws = 3, seed = 1), base)
  for (x in list(NULL, 1, "TRUE")) {
    expect_identical(res(condition_on_RE = x, seed = 1), base)
  }
  ## Seeds that set.seed() accepts.
  for (x in list(1.5, "1", TRUE, matrix(1))) {
    expect_identical(res(seed = x)$u, base$u)
  }
  expect_identical(res(seed = c(1, 2))$u, base$u)
  ## Numbers match integer-coded trait names.
  expect_identical(res(trait = 1, seed = 1), res(trait = "1", seed = 1))
  expect_identical(nrow(res(trait = 1:2, seed = 1)), 60L)

  rank <- res(type = "simulation_rank", nsim = 3, seed = 1)
  for (x in list(1.5, TRUE, matrix(1), c(1, 2))) {
    expect_identical(res(type = "simulation_rank", nsim = 3, seed = x)$u, rank$u)
  }
  expect_identical(res(type = "simulation_rank", nsim = "3", seed = 1)$u, rank$u)
  expect_identical(res(type = "simulation_rank", ndraws = matrix(3), seed = 1)$u,
                   rank$u)
  marginal <- function(x) {
    suppressWarnings(res(type = "simulation_rank", nsim = 3, seed = 1,
                         condition_on_RE = x))$u
  }
  for (x in list(NULL, NA, 0, "FALSE")) {
    expect_identical(marginal(x), marginal(FALSE))
  }
  expect_identical(marginal(matrix(TRUE)), rank$u)

  check <- function(...) predictive_check(fit, ..., seed = 1)
  expect_s3_class(check(type = NULL, stat = NULL, residual_type = NULL), "ggplot")
  for (x in list(Inf, -1, "2")) {
    expect_s3_class(check(type = "dens_overlay", max_count = x), "ggplot")
  }
  for (x in list(TRUE, matrix(2))) {
    expect_s3_class(check(type = "rootogram", max_count = x), "ggplot")
  }
  expect_s3_class(predictive_check(fit, "dens_overlay", seed = numeric()), "ggplot")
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
  expect_error(keep(meta, factor(NA_character_)), "No rows matched")
})
