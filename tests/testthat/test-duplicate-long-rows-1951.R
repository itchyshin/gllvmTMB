## refs #1951 / #1907: invalid duplicate long-format rows must be refused
## at fit time. Legitimate repeated measurements keep their observation
## index and must still fit.

.dup_ctrl <- gllvmTMBcontrol(n_init = 1L, se = FALSE)

.dup_fit <- function(...) {
  suppressMessages(gllvmTMB(..., silent = TRUE, control = .dup_ctrl))
}

test_that("single-observation Gaussian duplicate (unit, trait) rows are refused (#1951)", {
  skip_on_cran()
  set.seed(42)
  sim <- simulate_unit_trait(n_units = 8, n_obs_per_unit = 1, n_traits = 2, seed = 42)
  d <- sim$data
  dup <- rbind(d, d[1, ])

  fit_ok <- .dup_fit(value ~ indep(1 | unit), data = d, unit = "unit")
  expect_s3_class(fit_ok, "gllvmTMB_multi")
  expect_identical(as.integer(fit_ok$fit$convergence), 0L)
  expect_true(is.finite(as.numeric(logLik(fit_ok))))

  expect_error(
    .dup_fit(value ~ indep(1 | unit), data = dup, unit = "unit"),
    class = "gllvmTMB_duplicate_observation_rows"
  )
})

test_that("site-species duplicate long rows are refused (#1907)", {
  skip_on_cran()
  set.seed(1126)
  sim <- simulate_site_trait(
    n_sites = 20, n_species = 5, n_traits = 2,
    mean_species_per_site = 4, n_predictors = 0, seed = 18
  )
  d <- sim$data
  dup <- rbind(d, d[1, , drop = FALSE])

  fit_ok <- .dup_fit(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = d, unit = "site", family = gaussian()
  )
  expect_s3_class(fit_ok, "gllvmTMB_multi")
  expect_identical(as.integer(nobs(fit_ok)), nrow(d))

  expect_error(
    .dup_fit(
      value ~ 0 + trait + latent(0 + trait | site, d = 1),
      data = dup, unit = "site", family = gaussian()
    ),
    class = "gllvmTMB_duplicate_observation_rows"
  )
})

test_that("two-level repeated measures with an observation index still fit", {
  skip_on_cran()
  sim <- simulate_unit_trait(
    n_units = 12, n_obs_per_unit = 3, n_traits = 2,
    Lambda_B = matrix(c(0.7, 0.4), 2, 1), seed = 11
  )
  expect_gt(anyDuplicated(sim$data[c("unit", "trait")]), 0L)
  expect_identical(
    anyDuplicated(sim$data[c("unit", "observation", "trait")]),
    0L
  )
  fit <- .dup_fit(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = sim$data, unit = "unit"
  )
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_identical(as.integer(nobs(fit)), nrow(sim$data))
})

test_that("unlabeled replicates with different responses still fit", {
  skip_on_cran()
  set.seed(3)
  z <- rep(rnorm(15L), each = 6L)
  dat <- data.frame(
    unit = factor(rep(1:15, each = 6L)),
    trait = factor(rep(rep(c("a", "b"), each = 3L), times = 15L))
  )
  dat$value <- z + rnorm(nrow(dat), sd = 0.3)
  expect_gt(anyDuplicated(dat[c("unit", "trait")]), 0L)
  fit <- .dup_fit(
    value ~ 0 + trait + indep(0 + trait | unit),
    data = dat, unit = "unit"
  )
  expect_s3_class(fit, "gllvmTMB_multi")
})

test_that("clean wide fits still succeed", {
  skip_on_cran()
  skip_if_not_installed("tidyr")
  set.seed(9)
  z <- rnorm(20L)
  wide <- data.frame(
    unit = factor(1:20),
    a = 0.8 * z + rnorm(20L, sd = 0.5),
    b = 0.6 * z + rnorm(20L, sd = 0.5)
  )
  fit_ok <- .dup_fit(traits(a, b) ~ 1 + latent(1 | unit, d = 1), data = wide, unit = "unit")
  expect_s3_class(fit_ok, "gllvmTMB_multi")
})

test_that("binomial replicates distinguished by rep still fit", {
  skip_on_cran()
  set.seed(1496)
  d <- expand.grid(
    unit = factor(seq_len(12)),
    trait = factor(letters[1:2]),
    rep = 1:2
  )
  d$value <- rbinom(nrow(d), 1L, 0.5)
  expect_gt(anyDuplicated(d[c("unit", "trait")]), 0L)
  fit <- .dup_fit(
    value ~ 0 + trait + indep(0 + trait | unit),
    data = d, unit = "unit", family = binomial()
  )
  expect_s3_class(fit, "gllvmTMB_multi")
})

test_that("temporal occasions with repeated (series, trait) still fit", {
  skip_on_cran()
  dat <- expand.grid(
    series = paste0("s", 1:4), occasion = c(1L, 3L, 7L),
    trait = paste0("t", 1:3),
    KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE
  )
  dat$value <- as.numeric(factor(dat$trait)) + dat$occasion / 10
  expect_gt(anyDuplicated(dat[c("series", "trait")]), 0L)
  fit <- .dup_fit(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion),
    data = dat, unit = "series", family = gaussian()
  )
  expect_s3_class(fit, "gllvmTMB_multi")
})

test_that("replicated temporal measurements distinguished by measurement still fit", {
  skip_on_cran()
  dat <- expand.grid(
    series = paste0("s", 1:3), occasion = 1:3,
    measurement = c("m1", "m2"), trait = paste0("t", 1:3),
    KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE
  )
  dat$value <- as.numeric(factor(dat$trait)) + dat$occasion / 10
  expect_gt(anyDuplicated(dat[c("series", "trait", "occasion")]), 0L)
  fit <- suppressWarnings(.dup_fit(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion, replicate = measurement),
    data = dat, unit = "series", family = gaussian()
  ))
  expect_s3_class(fit, "gllvmTMB_multi")
})

test_that("Bernoulli rows stay one observation per indexed cell", {
  skip_on_cran()
  set.seed(8)
  sim <- simulate_unit_trait(n_units = 16, n_obs_per_unit = 1, n_traits = 2, seed = 8)
  d <- sim$data
  d$value <- rbinom(nrow(d), 1L, 0.5)
  fit <- .dup_fit(
    value ~ 0 + trait + indep(0 + trait | unit),
    data = d, unit = "unit", family = binomial()
  )
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_error(
    .dup_fit(
      value ~ 0 + trait + indep(0 + trait | unit),
      data = rbind(d, d[1, ]), unit = "unit", family = binomial()
    ),
    class = "gllvmTMB_duplicate_observation_rows"
  )
})
