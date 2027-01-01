## A trait-variance term belongs to one grouping slot, even when the same
## column is named for two of `unit`, `unit_obs`, `cluster` and `cluster2`.
## Entering it twice left only the sum of the two variances determined.

one_data <- function() {
  set.seed(2)
  d <- expand.grid(trait = factor(1:3), unit = factor(1:40), occ = 1:2, rep = 1:2)
  d$obs <- factor(paste(d$unit, d$occ))
  u <- matrix(rnorm(120), 3)
  v <- matrix(rnorm(240, 0, 0.7), 3)
  d$y <- u[cbind(as.integer(d$trait), as.integer(d$unit))] +
    v[cbind(as.integer(d$trait), as.integer(d$obs))] + rnorm(nrow(d), 0, 0.4)
  d
}

one_fit <- function(formula, ...) {
  suppressWarnings(suppressMessages(gllvmTMB(
    formula, data = one_data(), trait = "trait", unit = "unit", ...
  )))
}

variance_terms <- function(fit) {
  n <- table(factor(names(fit$opt$par), levels = c(
    "theta_diag_B", "theta_diag_W", "theta_diag_species", "theta_diag_cluster2"
  )))
  stats::setNames(as.integer(n), c("unit", "unit_obs", "cluster", "cluster2"))
}

within <- y ~ 0 + trait + indep(0 + trait | unit) + indep(0 + trait | obs)

test_that("a column used for unit_obs and another grouping is entered once", {
  skip_on_cran()
  once <- one_fit(within, unit_obs = "obs")
  cluster <- one_fit(within, unit_obs = "obs", cluster = "obs")
  cluster2 <- one_fit(within, unit_obs = "obs", cluster2 = "obs")
  expected <- c(unit = 3L, unit_obs = 3L, cluster = 0L, cluster2 = 0L)
  expect_identical(variance_terms(once), expected)
  expect_identical(variance_terms(cluster), expected)
  expect_identical(variance_terms(cluster2), expected)
  expect_equal(cluster$opt$par, once$opt$par, tolerance = 1e-6)
  expect_equal(cluster2$opt$par, once$opt$par, tolerance = 1e-6)
  expect_equal(
    extract_Sigma(cluster, level = "unit_obs")$Sigma,
    extract_Sigma(once, level = "unit_obs")$Sigma, tolerance = 1e-6
  )
})

test_that("cluster2 does not repeat a term on unit or cluster", {
  skip_on_cran()
  unit <- one_fit(y ~ 0 + trait + indep(0 + trait | unit), cluster2 = "unit")
  expect_identical(
    variance_terms(unit), c(unit = 3L, unit_obs = 0L, cluster = 0L, cluster2 = 0L)
  )
  cluster <- one_fit(within, cluster = "obs", cluster2 = "obs")
  expect_identical(
    variance_terms(cluster), c(unit = 3L, unit_obs = 0L, cluster = 3L, cluster2 = 0L)
  )
})

test_that("a latent() term and a shared variance are entered once", {
  skip_on_cran()
  latent <- one_fit(
    y ~ 0 + trait + latent(0 + trait | obs, d = 1), unit_obs = "obs", cluster = "obs"
  )
  expect_identical(variance_terms(latent)[["cluster"]], 0L)
  expect_identical(variance_terms(latent)[["unit_obs"]], 3L)
  shared <- one_fit(
    y ~ 0 + trait + indep(0 + trait | obs, common = TRUE),
    unit_obs = "obs", cluster2 = "obs"
  )
  expect_identical(
    variance_terms(shared), c(unit = 0L, unit_obs = 1L, cluster = 0L, cluster2 = 0L)
  )
})

test_that("a column used for both unit and unit_obs is entered once", {
  skip_on_cran()
  shared_axis <- y ~ 0 + trait + latent(0 + trait | unit, d = 1)
  once <- one_fit(shared_axis)
  both <- one_fit(shared_axis, unit_obs = "unit")
  expect_identical(names(both$opt$par), names(once$opt$par))
  expect_equal(both$opt$par, once$opt$par, tolerance = 1e-6)
})

test_that("different columns keep their own terms", {
  skip_on_cran()
  d <- one_data()
  d$site <- factor(as.integer(d$unit) %% 10)
  d$year <- factor(as.integer(d$obs) %% 8)
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    y ~ 0 + trait + indep(0 + trait | unit) + indep(0 + trait | obs) +
      indep(0 + trait | site) + indep(0 + trait | year),
    data = d, trait = "trait", unit = "unit", unit_obs = "obs",
    cluster = "site", cluster2 = "year"
  )))
  expect_identical(
    variance_terms(fit), c(unit = 3L, unit_obs = 3L, cluster = 3L, cluster2 = 3L)
  )
})

test_that("an ordinal variance that cannot be estimated still gives a warning", {
  skip_on_cran()
  set.seed(951)
  z <- matrix(rnorm(400), 2)
  d <- data.frame(
    unit = factor(rep(seq_len(200), each = 2)), trait = factor(rep(c("a", "b"), 200)),
    y = c(1L + (z > 0) + (z > 0.6))
  )
  fit <- NULL
  expect_warning(
    fit <- suppressMessages(gllvmTMB(
      y ~ 0 + trait + indep(0 + trait | unit), data = d, trait = "trait",
      unit = "unit", unit_obs = "unit", family = ordinal_probit()
    )),
    "not identified for single-observation ordinal"
  )
  expect_true(all(fit$report$sd_B < 1e-3))
})
